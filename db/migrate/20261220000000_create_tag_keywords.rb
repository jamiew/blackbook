class CreateTagKeywords < ActiveRecord::Migration[8.1]
  # One row per keyword in tags.gml_keywords, so /data?keywords= is an index
  # lookup. The LIKE '%word%' it replaces read every tag, ~40ms a page for a
  # rare word, and crawlers asked for thousands of them. The keyword leads the
  # primary key, so a lookup reads one range of the table.
  def change
    create_table :tag_keywords, primary_key: %i[keyword tag_id] do |t|
      t.string :keyword, null: false
      t.integer :tag_id, null: false
      t.index :tag_id
    end
    add_foreign_key :tag_keywords, :tags, on_delete: :cascade

    up_only { TagKeywordsBackfill.run(self) }
  end

  # The same split as Tag#keyword_list. Duplicates within a tag ("NYC,nyc")
  # collapse because the table's collation ignores case.
  module TagKeywordsBackfill
    def self.run(migration)
      rows = migration.select_rows("SELECT id, gml_keywords FROM tags WHERE gml_keywords <> ''")
      values = rows.flat_map do |id, keywords|
        keywords.split(',').map(&:strip).compact_blank.map { |keyword| [keyword, id] }
      end
      values.each_slice(1000) do |slice|
        tuples = slice.map { |keyword, id| "(#{migration.connection.quote(keyword)}, #{Integer(id)})" }
        migration.execute("INSERT IGNORE INTO tag_keywords (keyword, tag_id) VALUES #{tuples.join(', ')}")
      end
    end
  end
end
