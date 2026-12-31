admin = User.find_by!(login: ARGV.fetch(0), admin: true)
website = 'https://tagascii.sergioillan.es/'
matches = Visualization.where(name: ['Tag ASCII', 'TagASCII'])
                       .or(Visualization.where(website: [website, website.chomp('/')]))
abort 'Tag ASCII already submitted. Review the existing listing instead.' if matches.exists?

app = Visualization.create!(
  name: 'Tag ASCII', authors: 'Sergio Illán', kind: 'javascript', website: website,
  description: 'Graffiti tags drawn in ASCII from their pen data. ' \
               'Data: Graffiti Analysis 2.0, Evan Roth, CC BY-NC-SA 3.0 US.',
  user: admin, approver: admin, approved_at: Time.current
)
puts "/apps/#{app.id}"
