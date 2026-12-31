namespace :apps do
  desc 'Add the approved Tag ASCII listing (pass an existing admin login)'
  task :add_tag_ascii, [:owner_login] => :environment do |_task, args|
    owner = User.find_by(login: args[:owner_login])
    raise ArgumentError, 'Pass an existing admin login: apps:add_tag_ascii[login]' unless owner&.admin?

    website = 'https://tagascii.sergioillan.es/'
    candidates = Visualization.where(name: ['Tag ASCII', 'TagASCII'])
                              .or(Visualization.where(website: [website, website.chomp('/')])).limit(2).to_a
    raise ArgumentError, 'Multiple Tag ASCII listings; reconcile them manually first' if candidates.size > 1

    app = candidates.first || Visualization.create!(
      name: 'Tag ASCII', authors: 'Sergio Illán', kind: 'javascript',
      website: 'https://tagascii.sergioillan.es/',
      description: 'Graffiti tags drawn in ASCII from their pen data. ' \
                   'Uses the Graffiti Analysis 2.0 data by Evan Roth (CC BY-NC-SA 3.0 US).',
      user: owner, approved_by: owner.id, approved_at: 1.second.ago
    )
    app.update!(approved_by: owner.id, approved_at: 1.second.ago) unless app.approved?
    puts "Tag ASCII: /apps/#{app.id}"
  end
end
