class IndexKeywordsOfRecentTags < ActiveRecord::Migration[8.1]
  # create_tag_keywords shipped a deploy ahead of the code that keeps the table
  # current, so the table could exist before uploads wrote to it. This indexes
  # whatever arrived in between.
  def up
    Tag.where.not(gml_keywords: [nil, '']).where.not(id: TagKeyword.select(:tag_id)).find_each(&:index_keywords)
  end

  def down; end
end
