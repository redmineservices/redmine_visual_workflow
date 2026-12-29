# frozen_string_literal: true

Redmine::Plugin.register :redmine_visual_workflow do
  name 'Redmine Visual Workflow'
  author 'Redmine Services'
  author_url 'https://redmineservices.com'
  url 'https://github.com/redmineservices/redmine_visual_workflow'
  description 'Create, edit and copy workflows by tracker and role (Preview)'
  version '0.2.0-pre.1'
  requires_redmine version_or_higher: '6.0.0'

  menu :admin_menu, :visual_workflows, {controller: 'visual_workflows', action: 'index'},
       caption: :avw_title, after: :workflows, icon: 'workflows',
       html: {class: 'icon icon-workflows'}, if: proc { User.current.admin? }
end
