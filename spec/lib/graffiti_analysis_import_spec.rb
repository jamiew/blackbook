require 'rails_helper'
require 'tmpdir'
require Rails.root.join('lib/graffiti_analysis_import')

RSpec.describe GraffitiAnalysisImport do
  let(:gml) do
    <<~GML
      <GML><tag><header><client><name>seen</name></client></header><drawing><stroke>
        <pt><x>0.1</x><y>0.2</y><time>0</time></pt>
        <pt><x>0.3</x><y>0.4</y><time>1</time></pt>
      </stroke></drawing></tag></GML>
    GML
  end

  around do |example|
    Dir.mktmpdir do |directory|
      @source = Pathname.new(directory)
      @manifest = @source.join('manifest.tsv')
      example.run
    end
  end

  it 'verifies every byte without writing' do
    write_entry

    expect { importer(dry_run: true).run }.not_to change(Tag, :count)
    report = importer(dry_run: true).run
    expect(report).to have_attributes(verified: 1, created: 1, images_attached: 1, failed: [])
  end

  it 'imports attribution, provenance, historical date, GML, and original image once' do # rubocop:disable RSpec/MultipleExpectations
    write_entry

    expect { importer.run }.to change(Tag, :count).by(1)
    tag = Tag.order(:id).last
    expect(tag).to have_attributes(author: 'SEEN', title: 'Seen', application: 'Graffiti Analysis')
    expect(tag.created_at).to eq(Time.zone.parse('2009-11-28 12:00 UTC'))
    expect(tag.description).to include(described_class::SOURCE_MARKER, 'CC BY-NC-SA 3.0 US')
    expect(tag.image).to be_attached
    expect(tag.image.blob.metadata['generated']).to be(false)
    expect(Notification.where(subject: tag)).to be_empty

    expect { importer.run }.not_to change(Tag, :count)
    expect(importer.run).to have_attributes(reused: 1, created: 0, images_kept: 1, failed: [])
  end

  it 'repairs a matching historical row without replacing its GML' do
    write_entry
    tag = FactoryBot.create(:tag, data: gml, gml_application: 'seen', author: nil, title: nil,
                                  application: nil, description: 'Existing note.')

    expect { importer.run }.not_to change(Tag, :count)
    expect(tag.reload).to have_attributes(author: 'SEEN', title: 'Seen', application: 'Graffiti Analysis')
    expect(tag.description).to start_with('Existing note.')
    expect(tag.description).to include(described_class::SOURCE_MARKER)
    expect(tag.image).to be_attached
  end

  it 'refuses conflicting attribution instead of overwriting it' do
    write_entry
    tag = FactoryBot.create(:tag, data: gml, gml_application: 'seen', author: 'OTHER')

    report = importer.run

    expect(report.failed).to include(/credits "OTHER", expected "SEEN"/)
    expect(tag.reload.author).to eq('OTHER')
  end

  it 'refuses a source file whose checksum changed' do
    write_entry(source_sha256: '0' * 64)

    expect { importer.run }.not_to change(Tag, :count)
    expect(importer.run.failed).to include(/source file does not match the manifest/)
  end

  def importer(dry_run: false)
    described_class.new(dry_run:, manifest: @manifest, source_dir: @source)
  end

  def write_entry(source_sha256: nil)
    source_path = @source.join('seen/seen.gml')
    image_path = @source.join('seen/seen.jpg')
    source_path.dirname.mkpath
    source_path.write(gml)
    image_path.binwrite("\xFF\xD8archive-image\xFF\xD9")
    source_sha256 ||= Digest::SHA256.file(source_path).hexdigest
    image_sha256 = Digest::SHA256.file(image_path).hexdigest
    row = ['seen/seen.gml', 'gml', source_sha256, 'seen/seen.jpg', image_sha256,
           'SEEN', 'Seen', '2009-11-28', '', ''].join("\t")
    @manifest.write("# test manifest\n#{row}\n")
  end
end
