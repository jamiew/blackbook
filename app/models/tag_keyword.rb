# One keyword of one tag, kept in step with tags.gml_keywords by Tag, so
# keyword search is an index lookup. See the create_tag_keywords migration.
class TagKeyword < ApplicationRecord
  self.primary_key = %i[keyword tag_id]
end
