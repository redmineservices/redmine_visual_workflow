# frozen_string_literal: true

module RedmineVisualWorkflow
  class Editor
    LAYERS = %w[always author assignee].freeze
    class Invalid < StandardError; end
    class Stale < StandardError; end

    attr_reader :edges, :statuses, :projects, :revision, :permissions

    def initialize(tracker, role, overview, lock: false)
      @tracker = tracker
      @overview = overview
      @role = role
      @statuses = IssueStatus.sorted.pluck(:id, :name).to_h
      @projects = [0, 1].map { |from| overview.impact(role, from).map { |p| [p.id, p.name] }.sort }
      scope = WorkflowTransition.where(tracker_id: tracker.id, role_id: role.id)
      rows = (lock ? scope.lock : scope).order(:id).pluck(:old_status_id, :new_status_id, :author, :assignee)
      @permissions = FieldRules.new(tracker, role, overview, lock: lock)
      @revision = Digest::SHA256.hexdigest([User.current.id, tracker.id, role.id, statuses, projects, rows, permissions.snapshot].to_json)
      @edges = Set.new
      rows.each do |from, to, author, assignee|
        next if from == to || !statuses.key?(to) || !(from == 0 || statuses.key?(from))

        edges << [from, to, 'always'] unless author || assignee
        edges << [from, to, 'author'] if author
        edges << [from, to, 'assignee'] if assignee
      end
    end

    # Caller holds the tracker lock and transaction. Only touch modified pairs.
    def save!(expected, changes, field_changes = [])
      raise Stale unless revision == expected
      updates = permissions.prepare(field_changes, statuses)
      raise Invalid unless changes.is_a?(Array) && changes.size <= statuses.size**2 * 3
      raise Invalid if changes.empty? && updates.empty?

      updated = edges.dup
      pairs = Set.new
      changes.each do |entry|
        raise Invalid unless entry.is_a?(Array) && entry.size == 4

        from, to, layer, enabled = entry
        raise Invalid unless from.is_a?(Integer) && to.is_a?(Integer) && statuses.key?(to) && from != to
        raise Invalid unless statuses.key?(from) || (from.zero? && layer == 'always')
        raise Invalid unless Editor::LAYERS.include?(layer) && [true, false].include?(enabled)

        key = [from, to, layer]
        raise Invalid if edges.include?(key) == enabled || updated.include?(key) == enabled

        enabled ? updated.add(key) : updated.delete(key)
        pairs << [from, to]
      end

      rules = {}
      pairs.each do |from, to|
        flags = Editor::LAYERS.to_h { |layer| [layer, updated.include?([from, to, layer])] }
        (rules[from] ||= {})[to] = flags
      end
      permissions.apply!(updates)
      return edges.any? if rules.empty?

      WorkflowTransition.replace_transitions(@tracker, @role, rules)
      actual = self.class.new(@tracker, @role, @overview, lock: true)
      raise Invalid unless actual.edges == updated

      updated.any?
    end
  end
end
