require 'rails_helper'
require Rails.root.join('lib/tempt1_import')

RSpec.describe Tempt1Import do
  describe '#run' do
    before { FactoryBot.create(:user, login: 'tempt1') }

    it 'reports without writing when asked to verify' do
      expect { described_class.new(dry_run: true).run }.not_to change(Tag, :count)
    end

    it 'skips a tag that already has an image attached' do
      tag = FactoryBot.create(:tag, remote_image: 'temptTag-2009_8_23_13_21_12.gml')
      tag.image.attach(io: StringIO.new('x'), filename: 'a.png', content_type: 'image/png')

      expect(described_class.new(dry_run: true).run.skipped).to be >= 1
    end

    it 'leaves a tag alone when the recovered image is not on disk' do
      FactoryBot.create(:tag, remote_image: 'temptTag-not-recovered.gml')
      report = described_class.new(dry_run: true).run

      expect(report.missing).to include(/temptTag-not-recovered\.png/)
    end
  end
end
