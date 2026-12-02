xml.instruct!
xml.sitemapindex(xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9') do
  xml.sitemap { xml.loc pages_sitemap_url }
  @tag_files.each do |file, updated_at|
    xml.sitemap do
      xml.loc tags_sitemap_url(file)
      xml.lastmod updated_at.to_date.iso8601 if updated_at
    end
  end
end
