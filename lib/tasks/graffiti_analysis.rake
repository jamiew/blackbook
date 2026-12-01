namespace :graffiti_analysis do
  desc 'Verify the Graffiti Analysis archive without writing anything'
  task verify: :environment do
    require Rails.root.join('lib/graffiti_analysis_import')
    report = GraffitiAnalysisImport.new(dry_run: true).run
    report.print
    exit 1 if report.failed.any?
  end

  desc 'Import the verified Graffiti Analysis archive and original images'
  task import: :environment do
    require Rails.root.join('lib/graffiti_analysis_import')
    report = GraffitiAnalysisImport.new.run
    report.print
    exit 1 if report.failed.any?
  end
end
