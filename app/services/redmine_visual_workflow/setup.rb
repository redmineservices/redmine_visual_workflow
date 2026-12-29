# frozen_string_literal: true

module RedmineVisualWorkflow
  class Setup
    class Invalid < StandardError; end

    class Incompatible < Invalid; end

    attr_reader :tracker, :role, :source, :source_role, :impact, :before, :after, :arguments

    def initialize(tracker, params, lock: false)
      @tracker = tracker
      @overview = Overview.new(tracker)
      @role = eligible_role(params[:role_id])
      @arguments = {role_id: role.id, task: params[:task]}
      @before = rules(tracker, role, lock)
      raise Invalid unless params[:task] == 'copy'

      @source = Tracker.find_by(id: params[:source_id].to_s)
      raise Invalid unless source && source.id.to_s == params[:source_id].to_s

      @source_role = eligible_role(params[:source_role_id])
      raise Invalid if source == tracker && source_role == role

      @arguments.merge!(source_id: source.id, source_role_id: source_role.id)
      @after = rules(source, source_role, lock)
      raise Invalid unless after.any? { |type, from, to| type == 'WorkflowTransition' && from != to }

      check_destination!(lock)
      @impact = (@overview.impact(role, 0) | @overview.impact(role, 1)).sort_by(&:name)
    end

    def overwrite?
      before.any?
    end

    def signature
      Digest::SHA256.hexdigest([tracker.id, arguments, before, after, impact.map(&:id).sort].to_json)
    end

    def apply!
      WorkflowRule.copy_one(source, source_role, tracker, role)
      # Compare complete rows, including conditional flags and field permissions.
      raise Invalid unless rules(tracker, role, true).tally == after.tally
    end

    private

    def check_destination!(lock)
      fields = FieldRules.new(tracker, role, @overview, lock: lock).fields
      statuses = IssueStatus.ids.to_set
      after.each do |type, from, to, _, _, field, rule|
        case type
        when 'WorkflowPermission'
          meta = fields[field]
          raise Incompatible unless statuses.include?(from) && meta && !meta[:hidden]
          raise Incompatible unless %w[readonly required].include?(rule)
          raise Incompatible if rule == 'required' && meta[:required]
        when 'WorkflowTransition'
          raise Incompatible unless (from == 0 || statuses.include?(from)) && statuses.include?(to)
        else
          raise Incompatible
        end
      end
    end

    def eligible_role(id)
      @overview.eligible_roles.find { |item| item.id.to_s == id.to_s } || raise(Invalid)
    end

    def rules(tracker, role, lock)
      scope = WorkflowRule.where(tracker_id: tracker.id, role_id: role.id).order(:id)
      scope = scope.lock if lock
      scope.pluck(:type, :old_status_id, :new_status_id, :author, :assignee, :field_name, :rule)
    end
  end
end
