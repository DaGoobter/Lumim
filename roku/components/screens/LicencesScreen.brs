' Settings → Open-source licences. Keep in step with THIRD-PARTY-NOTICES.md at the top of the repository.
sub init()
    m.text = m.top.findNode("text")
    lines = [
        "Huefin © 2026 DaGoobter · PolyForm Noncommercial 1.0.0",
        "",
        "Huefin's own code may be read, built and used for any noncommercial purpose (PolyForm Noncommercial 1.0.0); it may not be sold, and the Huefin name and logo are reserved. Huefin for Roku includes one open-source part, under its own licence:",
        "",
        "Sora (typeface) 2.0",
        "Licence: SIL Open Font License 1.1",
        "Copyright 2019 The Sora Project Authors",
        "https://github.com/sora-xor/sora-font",
        "",
        "Everything else Huefin uses on a Roku (the video player, the screens and the network) is part of the Roku itself.",
        "",
        "Dolby, Dolby Vision, Dolby Atmos and the double-D symbol are trademarks of Dolby Laboratories Licensing Corporation; DTS is a trademark of DTS, Inc. Huefin is not made, endorsed or certified by Dolby or DTS. It names these formats only to tell you what a file contains and how your device will play it.",
        "",
        "------------------------------",
        ""
    ]
    ofl = ReadAsciiFile("pkg:/fonts/Sora-OFL.txt")
    if ofl = "" then ofl = "The full SIL Open Font License 1.1 is at https://openfontlicense.org"
    m.text.text = lines.Join(Chr(10)) + Chr(10) + ofl
end sub

sub onTakeFocus()
    m.text.setFocus(true)
end sub
