extends TestCase
## BuildVersion.resolve(): the cases a release must get right (missing / blank / BOM stamp, editor runs) and semver().


func setup() -> void:
	var bom := String.chr(0xFEFF)
	eq(BuildVersion.resolve(true, "0.2.0+20261205.153012.g1a2b3c4\n", false), "0.2.0+20261205.153012.g1a2b3c4", "export reads the stamp")
	eq(BuildVersion.resolve(true, bom + "0.2.0+x\r\n", false), "0.2.0+x", "a BOM and CRLF are trimmed")
	eq(BuildVersion.resolve(false, "", false), BuildVersion.UNKNOWN, "no stamp in an export")
	eq(BuildVersion.resolve(true, "  \n", false), BuildVersion.UNKNOWN, "a blank stamp")
	eq(BuildVersion.resolve(true, "0.2.0+x", true, "0.3.0\n"), "dev (0.3.0)", "the editor never shows a leftover stamp")
	eq(BuildVersion.resolve(false, "", true, bom + "0.3.0"), "dev (0.3.0)", "VERSION with a BOM")
	eq(BuildVersion.resolve(false, "", true, ""), "dev (%s)" % BuildVersion.UNKNOWN, "no VERSION in the editor")
	# This run is a source run: VERSION is the repo's.
	var semver := FileAccess.get_file_as_string("res://VERSION").strip_edges()
	check(semver.split(".").size() == 3, "VERSION is a semver: '%s'" % semver)
	eq(BuildVersion.text(), "dev (%s)" % semver, "text() in a source run")
	eq(BuildVersion.semver(), semver, "semver() in a source run")
	var label := BuildVersion.make_label()
	check(label.text.ends_with(BuildVersion.text()), "the label shows the stamp")
	label.free()
	finish()
