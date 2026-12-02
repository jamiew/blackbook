xml.instruct!
xml.urlset(xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9') do
  [root_url, tags_url, visualizations_url, users_url, upload_url, about_url, activity_url].each do |url|
    xml.url { xml.loc url }
  end
  (Tag::SETS.keys - ['featured']).each do |set|
    xml.url { xml.loc tag_set_url(set) }
  end
  @docs.each do |doc|
    xml.url { xml.loc request.base_url + doc.url_path }
  end
  [@apps.map { |app| [visualization_url(app), app.updated_at] },
   @users.map { |user| [user_url(user), user.updated_at] }].flatten(1).each do |url, updated_at|
    xml.url do
      xml.loc url
      xml.lastmod updated_at.to_date.iso8601 if updated_at
    end
  end
end
