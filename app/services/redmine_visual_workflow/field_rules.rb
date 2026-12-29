# frozen_string_literal: true

module RedmineVisualWorkflow
  class FieldRules
    attr_reader :fields, :rules, :used, :snapshot

    def initialize(tracker, role, overview, lock:)
      @tracker, @role = tracker, role
      @used = overview.statuses.map(&:id).sort
      @fields = {}
      (Tracker::CORE_FIELDS_ALL - tracker.disabled_core_fields).each do |name|
        @fields[name] = {required: %w[project_id tracker_id subject priority_id is_private].include?(name)}
      end
      visible_ids = role.custom_fields.ids.to_set
      tracker.custom_fields.sort_by(&:id).each do |field|
        @fields[field.id.to_s] = {name: field.name, required: field.is_required?,
                                 hidden: !field.visible? && !visible_ids.include?(field.id)}
      end
      scope = WorkflowPermission.where(tracker_id: tracker.id, role_id: role.id)
      rows = (lock ? scope.lock : scope).order(:id).pluck(:old_status_id, :field_name, :rule)
      @snapshot = [used, fields, rows]
      @rules = {}
      rows.each do |status, field, rule|
        next unless fields.key?(field)

        (@rules[field] ||= {})[status] = rule
      end
    end

    def prepare(changes, statuses)
      raise Editor::Invalid unless changes.is_a?(Array) && changes.size <= fields.size * statuses.size

      updates = {}
      changes.each do |entry|
        raise Editor::Invalid unless entry.is_a?(Array) && entry.size == 3

        id, field, rule = entry
        meta = fields[field]
        raise Editor::Invalid unless id.is_a?(Integer) && statuses.key?(id) && meta && !meta[:hidden]
        raise Editor::Invalid unless ['', 'required', 'readonly'].include?(rule)
        raise Editor::Invalid if rule == 'required' && meta[:required]
        raise Editor::Invalid if updates[id]&.key?(field) || rules.dig(field, id).to_s == rule

        (updates[id] ||= {})[field] = rule
      end
      updates
    end

    def apply!(updates)
      return if updates.empty?

      WorkflowPermission.replace_permissions(@tracker, @role, updates)
      # Redmine uses non-bang creates. Verify every change inside the caller's transaction.
      persisted = WorkflowPermission.where(tracker_id: @tracker.id, role_id: @role.id,
                                            old_status_id: updates.keys).
        pluck(:old_status_id, :field_name, :rule).group_by { |id, field, _| [id, field] }
      updates.each do |id, changes|
        changes.each do |field, rule|
          actual = persisted.fetch([id, field], []).map(&:last)
          raise Editor::Invalid unless actual == (rule.empty? ? [] : [rule])
        end
      end
    end
  end
end
