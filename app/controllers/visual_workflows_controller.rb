# frozen_string_literal: true

class VisualWorkflowsController < ApplicationController
  layout 'admin'
  self.main_menu = false
  menu_item :visual_workflows
  before_action :require_admin
  before_action :load_tracker
  rescue_from ActiveRecord::RecordNotFound do
    render_404
  end

  def index
    @trackers = Tracker.order(:name, :id)
    @task = params[:task].presence_in(%w[new edit copy])
    return unless @tracker

    load_context
    if @task
      if @task == 'copy'
        @source = Tracker.find_by(id: params[:source_id]) || @tracker
        configured = WorkflowTransition.where(tracker_id: @source.id).
          where('old_status_id <> new_status_id').distinct.pluck(:role_id)
        @source_roles = @overview.eligible_roles.select { |role| configured.include?(role.id) }
      end
      return
    end
    @editor = RedmineVisualWorkflow::Editor.new(@tracker, @role, @overview) if @role
  end

  def save_changes
    @tracker.with_lock do
      overview = RedmineVisualWorkflow::Overview.new(@tracker)
      role = overview.eligible_roles.find { |item| item.id.to_s == params[:role_id].to_s }
      raise ActiveRecord::RecordNotFound unless role

      editor = RedmineVisualWorkflow::Editor.new(@tracker, role, overview, lock: true)
      has_edges = editor.save!(params[:revision], params[:changes], params.fetch(:field_changes, []))
      target = {tracker_id: @tracker.id, view: 'roles'}
      target[:role_id] = role.id if has_edges
      target[:display] = 'fields' if has_edges && params[:display] == 'fields'
      @location = visual_workflows_path(target)
    end
    flash[:notice] = l(:notice_successful_update)
    render json: {location: @location}
  rescue RedmineVisualWorkflow::Editor::Invalid
    head :unprocessable_entity
  rescue RedmineVisualWorkflow::Editor::Stale
    head :conflict
  end

  def users
    load_context
    raise ActiveRecord::RecordNotFound unless @selected_project && @role

    @users = User.active.joins(members: :member_roles).
      where(members: {project_id: @selected_project.id}, member_roles: {role_id: @role.id}).
      distinct.sorted
  end

  def review_setup
    @setup = RedmineVisualWorkflow::Setup.new(@tracker, params)
    @names = IssueStatus.pluck(:id, :name).to_h.merge(0 => l(:label_issue_new))
    @fields = IssueCustomField.pluck(:id, :name).to_h
    @confirmation = setup_verifier.generate(
      [User.current.id, @tracker.id, @setup.arguments, @setup.signature], expires_in: 15.minutes
    )
  rescue RedmineVisualWorkflow::Setup::Invalid => error
    flash[:error] = l(error.is_a?(RedmineVisualWorkflow::Setup::Incompatible) ? :avw_incompatible : :avw_invalid_setup)
    redirect_to visual_workflows_path(tracker_id: @tracker.id, task: 'copy', source_id: params[:source_id].to_s)
  end

  def apply_setup
    user_id, tracker_id, arguments, signature = setup_verifier.verified(params[:confirmation].to_s)
    raise RedmineVisualWorkflow::Setup::Invalid unless user_id == User.current.id && tracker_id == @tracker.id

    args = arguments.symbolize_keys
    Tracker.transaction do
      Tracker.where(id: [tracker_id, args[:source_id]].compact).order(:id).lock.load
      @setup = RedmineVisualWorkflow::Setup.new(@tracker, args, lock: true)
      raise RedmineVisualWorkflow::Setup::Invalid unless @setup.signature == signature
      raise RedmineVisualWorkflow::Setup::Invalid if @setup.overwrite? && params[:replace] != '1'

      @setup.apply!
    end
    flash[:notice] = l(:notice_successful_update)
    redirect_to visual_workflows_path(tracker_id: @tracker.id, view: 'roles', role_id: @setup.role.id)
  rescue RedmineVisualWorkflow::Setup::Invalid
    render_error(message: l(:avw_stale), status: 409)
  end

  private

  def setup_verifier
    Rails.application.message_verifier('redmine_visual_workflow.setup')
  end


  def load_tracker
    return if action_name == 'index' && params[:tracker_id].blank?

    @tracker = Tracker.find_by(id: params[:tracker_id].to_s)
    raise ActiveRecord::RecordNotFound unless @tracker && @tracker.id.to_s == params[:tracker_id]
  end

  def load_context
    @overview = RedmineVisualWorkflow::Overview.new(@tracker)
    @by_role = params[:view] == 'roles'
    @context = {tracker_id: @tracker.id, view: @by_role ? 'roles' : 'projects'}
    if params[:project_id].present?
      raise ActiveRecord::RecordNotFound if @by_role

      @selected_project = @overview.tracker_projects.find { |p| p.id.to_s == params[:project_id] }
      raise ActiveRecord::RecordNotFound unless @selected_project

      @context[:project_id] = @selected_project.id
    end
    @roles = @selected_project ? @overview.roles_for(@selected_project) : @overview.roles
    return if params[:role_id].blank?

    @roles = @overview.eligible_roles if @by_role && params[:start] == '1'
    @role = @roles.find { |r| r.id.to_s == params[:role_id] }
    raise ActiveRecord::RecordNotFound unless @role && (@by_role || @selected_project)

    @context[:role_id] = @role.id
  end
end
