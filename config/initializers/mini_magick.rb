# ImageMagick prints warnings for things it shrugs off, such as broken XMP
# metadata in old profile photos ("ParseError missing >"). They read like bad
# uploads in the logs and are not. Real failures still raise MiniMagick::Error.
MiniMagick.warnings = false
