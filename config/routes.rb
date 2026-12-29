get 'admin/visual_workflows', to: 'visual_workflows#index', as: :visual_workflows
get 'admin/visual_workflows/users', to: 'visual_workflows#users', as: :visual_workflow_users
post 'admin/visual_workflows/review', to: 'visual_workflows#review_setup', as: :review_visual_setup
post 'admin/visual_workflows/create', to: 'visual_workflows#apply_setup', as: :apply_visual_setup
patch 'admin/visual_workflows/changes', to: 'visual_workflows#save_changes', as: :save_visual_changes
