# Bundled libraries

These are third-party libraries, shipped unchanged under their own licences.
They are NOT covered by ForeverForge's All Rights Reserved licence.

| Library | Licence | Source |
|---|---|---|
| LibStub | Public domain | https://www.wowace.com/projects/libstub |
| CallbackHandler-1.0 | BSD (see file header) | https://www.wowace.com/projects/callbackhandler |
| LibSharedMedia-3.0 | LGPL v2.1 | https://www.curseforge.com/wow/addons/libsharedmedia-3-0 |

LibStub loads each library once, so another addon carrying its own copy
shares the newest one instead of loading a second. ForeverForge registers its
own fonts and bar textures with LibSharedMedia, and every font, texture and
sound other addons register shows up in ForeverForge's pickers.
