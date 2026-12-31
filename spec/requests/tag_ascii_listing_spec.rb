require 'rails_helper'
require 'rake'

RSpec.describe 'Tag ASCII directory listing' do
  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('apps:add_tag_ascii')
    Rake::Task['apps:add_tag_ascii'].reenable
  end

  it 'adds an approved listing to an existing installation that visitors can browse' do
    owner = create(:admin)
    create(:visualization, name: 'Existing app', approved_at: 1.day.ago)
    expect(Rake::Task.task_defined?('apps:add_tag_ascii')).to be(true)

    Rake::Task['apps:add_tag_ascii'].invoke(owner.login)

    app = Visualization.find_by!(name: 'Tag ASCII')
    expect(app).to have_attributes(authors: 'Sergio Illán', kind: 'javascript',
                                   website: 'https://tagascii.sergioillan.es/', user_id: owner.id,
                                   approved_by: owner.id)
    get '/apps'
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.css('.tag-card__title').map(&:text)).to include('Tag ASCII', 'Existing app')
    get "/apps/#{app.id}"
    expect(response.body).to include('Sergio Illán', 'https://tagascii.sergioillan.es/',
                                     'Graffiti tags drawn in ASCII from their pen data.')
  end

  it 'can be rerun without changing the listing or adding notifications' do
    owner = create(:admin)
    task = Rake::Task['apps:add_tag_ascii']
    task.invoke(owner.login)
    app = Visualization.find_by!(name: 'Tag ASCII')
    attributes = app.attributes
    notifications = Notification.count

    task.reenable
    expect { task.invoke(owner.login) }.not_to change(Visualization, :count)
    expect(app.reload.attributes).to eq(attributes)
    expect(Notification.count).to eq(notifications)
  end

  it 'approves an existing submission for the same site without replacing its owner or metadata' do
    admin = create(:admin)
    existing = create(:visualization, name: 'TagASCII', website: 'https://tagascii.sergioillan.es',
                                      description: 'Owner-edited description')
    original = existing.attributes.except('approved_at', 'approved_by', 'updated_at')
    task = Rake::Task['apps:add_tag_ascii']

    expect { task.invoke(admin.login) }.not_to change(Visualization, :count)
    expect(existing.reload).to be_approved
    expect(existing.approved_by).to eq(admin.id)
    expect(existing.attributes.except('approved_at', 'approved_by', 'updated_at')).to eq(original)
  end

  it 'requires an existing admin login before writing anything' do
    user = create(:user)
    task = Rake::Task['apps:add_tag_ascii']

    expect { task.invoke(user.login) }.to raise_error(ArgumentError, /existing admin login/)
    expect(Visualization.count).to eq(0)
  end

  it 'refuses ambiguous existing listings rather than approving an arbitrary record' do
    owner = create(:admin)
    create(:visualization, name: 'Tag ASCII')
    create(:visualization, name: 'Another name', website: 'https://tagascii.sergioillan.es/')
    task = Rake::Task['apps:add_tag_ascii']

    expect { task.invoke(owner.login) }.to raise_error(ArgumentError, /Multiple Tag ASCII listings/)
    expect(Visualization.approved.count).to eq(0)
  end
end
