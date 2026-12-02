xml.instruct!
xml.urlset(xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9',
           'xmlns:image' => 'http://www.google.com/schemas/sitemap-image/1.1') do
  @tags.each do |tag|
    xml.url do
      xml.loc tag_url(tag)
      xml.lastmod tag.updated_at.to_date.iso8601 if tag.updated_at
      # The original upload, which needs no processing to serve. Tags without
      # one have a drawn card, but drawing 70,000 of them for an image crawler
      # is not worth it.
      xml.image(:image) { xml.image(:loc, rails_blob_url(tag.image)) } if tag.image.attached?
    end
  end
end
