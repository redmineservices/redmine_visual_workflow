# frozen_string_literal: true

module RedmineVisualWorkflow
  class Overview
    attr_reader :eligible_roles, :roles, :statuses, :projects, :initials, :tracker_projects

    def initialize(tracker)
      @tracker = tracker
      @status_ids = Hash.new { |hash, id| hash[id] = Set.new }
      @project_ids = Hash.new { |hash, id| hash[id] = Set.new }
      @eligible_roles = Role.sorted.select(&:consider_workflow?)
      load_transitions
      @roles = @eligible_roles.select { |role| @status_ids.key?(role.id) }
      @statuses = IssueStatus.where(id: @status_ids.values.flat_map(&:to_a).uniq).sorted.to_a
      @initials = build_initials
      load_projects
    end

    def statuses_for(role)
      @statuses.select { |status| @status_ids[role.id].include?(status.id) }
    end

    def projects_for(role)
      return [] unless applicable?(role)

      @projects.select { |project| @project_ids[role.id].include?(project.id) }
    end

    def roles_for(project)
      @roles.select { |role| applicable?(role) && @project_ids[role.id].include?(project.id) }
    end

    def statuses_for_project(project)
      ids = roles_for(project).each_with_object(Set.new) { |role, set| set.merge(@status_ids[role.id]) }
      @statuses.select { |status| ids.include?(status.id) }
    end

    def impact(role, from)
      permission = from.zero? ? :add_issues : :edit_issues
      return [] unless role.permissions_tracker?(permission, @tracker)

      @tracker_projects.select { |project| @project_ids[role.id].include?(project.id) }
    end

    def hue(role)
      (role.id * 137.508).round % 360
    end

    private

    def load_transitions
      # Match Redmine's "used statuses" filter. Origin 0 means a new issue.
      @creation = Set.new
      @editing = Set.new
      WorkflowTransition.where(tracker_id: @tracker.id, role_id: @eligible_roles.map(&:id)).
        where('old_status_id <> new_status_id').distinct.
        pluck(:role_id, :old_status_id, :new_status_id).each do |id, from, to|
          @status_ids[id] << to
          if from.zero?
            @creation << id
          else
            @editing << id
            @status_ids[id] << from
          end
        end
    end

    def build_initials
      # Resolve collisions against all roles, so switching tracker never changes the badge.
      names = Role.order(:id).pluck(:id, :name).to_h.transform_values do |name|
        words = name.upcase.scan(/[[:alnum:]]+/)
        words.size > 1 ? words.first(4).map(&:first).join : name.upcase.first(3)
      end
      counts = names.values.tally
      names.to_h { |id, code| [id, counts[code] > 1 ? "#{code}·#{id}" : code] }
    end

    def applicable?(role)
      (@creation.include?(role.id) && role.permissions_tracker?(:add_issues, @tracker)) ||
        (@editing.include?(role.id) && role.permissions_tracker?(:edit_issues, @tracker))
    end

    def load_projects
      @projects = []

      @tracker_projects = @tracker.projects.active.has_module(:issue_tracking).reorder(:name, :id).
        select(:id, :name, :identifier, :is_public).to_a
      public_ids = @tracker_projects.select(&:is_public?).map(&:id).to_set
      ids = @eligible_roles.map(&:id).to_set
      overrides = Hash.new { |hash, type| hash[type] = Set.new }
      # Group and inherited roles are propagated to user memberships by Redmine.
      Member.active.joins(:member_roles).where(project_id: @tracker_projects.map(&:id)).
        where(users: {type: %w[User GroupAnonymous GroupNonMember]}).distinct.
        pluck(:project_id, 'users.type', 'member_roles.role_id').each do |project_id, type, role_id|
          if type != 'User'
            overrides[type] << project_id
            next unless public_ids.include?(project_id)
          end
          @project_ids[role_id] << project_id if ids.include?(role_id)
        end
      @eligible_roles.select(&:builtin?).each do |role|
        type = role.anonymous? ? 'GroupAnonymous' : 'GroupNonMember'
        @project_ids[role.id].merge(public_ids - overrides[type])
      end
      used = @roles.select { |role| applicable?(role) }.each_with_object(Set.new) do |role, set|
        set.merge(@project_ids[role.id])
      end
      @projects = @tracker_projects.select { |p| used.include?(p.id) }
    end
  end
end
