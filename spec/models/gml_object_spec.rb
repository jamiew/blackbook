require 'rails_helper'

RSpec.describe GmlObject, type: :model do
  it 'factory should work' do
    expect do
      FactoryBot.create(:gml_object)
    end.not_to raise_error

    gml = FactoryBot.build(:gml_object)
    expect(gml.valid?).to be(true)
  end

  it 'fails to create without a tag_id' do
    expect do
      FactoryBot.create(:gml_object, tag_id: nil)
    end.to raise_error
  end

  it 'fails to create without any data' do
    expect do
      FactoryBot.create(:gml_object, data: nil)
    end.to raise_error
  end

  it 'calls store_on_disk after_save' do
    gml = FactoryBot.build(:gml_object)
    expect(gml).to receive(:store_on_disk)
    gml.save!
  end

  it 'takes tag_id from a Tag' do
    tag = FactoryBot.create(:tag)
    gml = described_class.new(tag: tag)
    expect(gml.tag_id).to eq(tag.id)
    expect(gml.data).not_to be_blank
    expect(gml).to be_valid
  end

  describe "#store_on_disk" do
    it "fails if tag_id is blank" do
      gml = FactoryBot.build(:gml_object, tag_id: nil)
      expect(gml.read_from_disk).to be_nil
      expect { gml.store_on_disk }.to raise_error
    end

    it "writes the GML to disk and reads it back" do
      gml = FactoryBot.create(:gml_object)
      expect { gml.store_on_disk }.not_to raise_error

      expect(gml.data).not_to be_blank
      expect(gml.data).to include('<gml>')

      expect(gml.read_from_disk).to eq(gml.data)
    end
  end

  describe '#read_from_disk' do
    it 'reads back what was stored' do
      gml = FactoryBot.create(:gml_object)
      gml.store_on_disk

      new_gml = described_class.new(tag_id: gml.tag_id)
      expect(new_gml.read_from_disk).to eq(gml.data)
      expect(new_gml.read_from_disk).to include('<gml>')
    end

    it "returns nothing if file is missing" do
      gml = FactoryBot.build(:gml_object, tag_id: 1)
      FileUtils.rm_f(gml.filename)
      expect(File.exist?(gml.filename)).to be(false)
      expect(gml.read_from_disk).to be_nil
    end
  end
end
