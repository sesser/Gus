# User guide
<!-- Author's note: this guide is also the app's Help Book. See the comments in Sources/HelpBook/Guide.swift (## chapters, ### topics) and Sources/HelpBook/GuideMarkers.swift (book markers). -->

How to use the app day to day, one topic at a time. In the app, **Help ▸ ‹app name› Help** opens this
guide, and **Help ▸ Search** finds its topics.
<!-- book: not-in-book -->
To build the app, see the [README](../README.md).
<!-- /book -->

## Importing

<!-- book: importer-only -->

### About the importer

The importer is a separate, smaller app that copies the photos on a card or in a folder to a folder on this
Mac, with no library. It has no servers, no Settings and no catalog: it only copies. The originals on the card
stay as they are unless you ask for them to be deleted after a copy has been checked. The metadata preset
you choose is written into new sidecar files beside the copies, and a sidecar that is already there is never
changed. The importer does not know which photos you already have, so it marks no duplicates. The library
app can import the copies later.

It can make a second, checked copy in another folder at the same time (see
[Backing up during an import](#backing-up-during-an-import)).

<!-- /book -->

### Importing from a card or folder

<!-- book: library-only -->
**File ▸ Import from Card or Folder…** (⌘I) opens the import window.
<!-- /book -->
The import window opens by itself when a card (any volume with a `DCIM`
folder) is inserted.
<!-- book: library-only -->
You can turn that off in **Settings** ▸ **General**.
<!-- /book -->
The source pop-up in the toolbar lists cards and chosen folders
(⌘O chooses another folder, ⌘R rescans); the subtitle
shows how many shots are picked and the newest photo's camera with its
shutter count.
<!-- book: library-only -->
The pop-up also lists the Immich servers you added (see [Importing from an Immich server](#importing-from-an-immich-server),
where nothing is checked until you check it).
<!-- /book -->
If a folder in the source can't be opened, an alert names it before you import.
Its photos are not in the grid and are not copied, so don't erase the originals
until you have copied them. If you can give yourself access to the folder in
the Finder, rescan (⌘R) to include them.
Each shot has a check box: click a
tile, or Space on the focused one, to include or leave it out; shift-click
sets a range; ⌘A and ⇧⌘A (or the toolbar's Selection menu) pick all or none,
and the same menu shows videos.
<!-- book: library-only -->
The same menu also shows the photos already in the library (marked
In Library and never imported).
<!-- /book -->
RAW+JPEG pairs are one tile. **Import N Photos** in the toolbar
(or Return) starts; it becomes **Stop** (⌘.) while copying, with progress
beside it. Every copy is read back and compared by hash before it counts.
**Stop** keeps everything copied and checked so far; if one file of a RAW+JPEG
pair is done, the other is copied before the import stops. With a backup
folder, it first finishes both copies of the photo in progress.
<!-- book: library-only -->
Those files are in the library, so importing the card again takes only the
rest. With a backup folder, it also backs up the ones in the library that the
backup folder lacks.
<!-- /book -->
<!-- book: importer-only -->
They stay in the destination folder.
<!-- /book -->

Files with the same content are copied only once in an import, and the others
are not deleted even if you have the originals deleted. In an import without a
backup folder, the summary at the end counts each of them as a duplicate, not
as an imported file.

An import with a backup folder ends with a summary of what is backed up and
what is not. **File ▸ Show Import Summary** opens it again until the next
import (see [Backing up during an import](#backing-up-during-an-import)).

### Import options

The options inspector (⌥⌘I) sets the destination folder and
the subfolder and file name templates (tokens such as `{capture:yyyy-MM-dd}`,
`{import:yyyy}`, `{model}`, `{lens}`, `{name}`, `{number}`, `{seq:4}`,
`{counter:5}`, `{job}`, shown in the field as named pills such as Capture
Year; the Insert menu adds them, typing `{…}` makes one when you leave the
field, copy and paste keep the `{…}` form, and an example under the field
shows the result), a job code and a metadata preset (creator, copyright such as
`© {capture:yyyy} Your Name`, usage terms, description, contact; written to sidecars, the
copies stay identical to the originals).
<!-- book: library-only -->
It also sets the project: a new one named from a template, or an existing one.
<!-- /book -->
**Also copy to a backup folder** makes a second copy of every file (see
[Backing up during an import](#backing-up-during-an-import)).
Optionally, the originals that were copied and checked
are deleted from the card (after a confirmation) and the card is ejected.
With a backup folder, an original is deleted only if both of its copies were checked.
Each file is checked again just before it is deleted, and one that no longer
matches what was copied is kept. If the card you imported is no longer there when
you confirm, or another one is in its place, nothing is deleted.
A file you are importing that already lies where the import would put it, as
can happen when you import a folder inside the destination, is not deleted,
because it and the imported photo are one file. When the source and the
destination are on different drives and one of them is a network drive, the app
can't always tell a second copy at the destination from the same file reached
another way, so when it finds a file already there it does not delete the one
on the source.
<!-- book: library-only -->
Photos already in the library are not imported again, so they are not deleted
either: after **Stop**, importing the card again leaves on the card the photos
that the first import copied.
<!-- /book -->
<!-- book: importer-only -->
If you **Stop** an import from a card to a network drive and run it again, the
photos copied the first time stay on the card. Once you have opened them on the
drive, you can delete them from the card yourself. If the source is a folder
rather than a card, first make sure that it and the destination really are two
folders: a network drive can show one folder in two places.
<!-- /book -->

### Backing up during an import

An import from a card or folder can copy every file to two places: the destination folder and a
backup folder, for example on an external disk. In the options inspector (⌥⌘I), check **Also copy to a
backup folder** and choose the folder. Both choices are remembered for the next import.

Each file has the same subfolder and name in both folders, and each copy is read back and compared with the
original before it counts. A file already in the backup folder is never replaced: if it is identical, it
counts as the backup. Sidecar files, including those of a metadata preset, are only written beside the copies
in the destination folder.
<!-- book: library-only -->
The backup folder is not added to the library.
<!-- /book -->

The import does not start, and says why, if the backup folder can't be found or written to, if it is the
source or the destination folder, is inside one of them, or contains one of them.
<!-- book: library-only -->
A folder that holds photos of the library is refused too.
<!-- /book -->
If the backup folder is on the same disk as the source or the destination folder, the app warns you before
each import, because one failed or erased disk would then take both copies. You can go on with **Import Anyway**.
<!-- book: library-only -->
When there is nothing new to import, the button says **Back Up Anyway**.
<!-- /book -->
The backup folder is checked before anything is copied, which can take a while if its disk is asleep. Turning
the backup off, or choosing another backup or destination folder, during that check cancels the import. Start
it again when you are ready.

If a file can't be backed up, the import goes on, and the file's copy in the destination folder stays. When
the import ends, a summary says how many files are backed up, lists the ones that are not with the reason,
and counts the files on the card that were left out. The summary speaks only for what the import can read:
from a card, the photos and videos in its `DCIM` folder, in formats the app reads. Some cameras record video
in other folders, and the import does not copy it. If the import sees photos or videos that it doesn't list,
on the card or in the folder, the summary says so. They are not backed up: copy them yourself. It knows these
files by their names and only for certain formats, so no warning doesn't mean that there is nothing else.
The import never looks inside a Photos library, so what is in one is neither copied nor warned about.
Erase a card only when the summary says that every photo and video the import can read is backed up, and you
know the card holds nothing else you want.

To finish a backup that was stopped or failed, import from the same card again with the same folders. Only
what is missing is copied. If a different file in the backup folder has a photo's name, first move or rename
that file, or choose another backup folder.
<!-- book: library-only -->
Photos on the card that are already in the library are backed up too, if their library copies are in the
destination folder, and you can do this when there is nothing new to import: the button then says
**Back Up N Photos**. Photos stored outside the destination folder are not backed up. To back them up, choose a
destination folder that contains them and import again.

There is one exception. If a new photo reaches the backup folder but its copy in the destination folder
fails, and your subfolders or file names use a sequence number, a counter, the import date or a job code, the
next import can name it differently. The backup folder then gets a second copy of it. The summary warns you
when this can happen.
<!-- /book -->
<!-- book: importer-only -->
This works when the files get the same names as before. If your subfolders or file names use a sequence number,
a counter, the import date or a job code, a second import can name files differently and make second copies.
To avoid that, import the same photos with the same job code, on the same day.
<!-- /book -->

<!-- book: library-only -->

### Importing from an Immich server

In the import window's source pop-up,
choose **Add Server…** (also in the File menu while the import window is in
front, and in the window's empty state). Give the server a name (left empty,
it is the address's host), its address and an API key. An address without
`https://` or `http://` gets `https://`; a trailing slash and `/api` are
dropped, a port and a path such as `/immich` are kept, and **Will connect to**
shows where the key will go. Create the key in Immich, in your account
settings; importing needs these permissions: asset.read, asset.view,
asset.download, album.read and user.read (user.read tells the app which photos
are your own; a key that can do more is accepted, and importing still only
reads). Publishing needs others (see [Publishing to an Immich server](#publishing-to-an-immich-server)); one key can do both. This Mac keeps its copy of the key in the
Keychain and nowhere else. **Add** (Return) checks the server; while it does, the sheet
says **Checking the server…**. Each problem is named under the field it
concerns: the server can't be reached; it doesn't look like an Immich server;
the key was rejected; the key is missing permissions (naming them); the
server is too old (Immich 3.2.0 or newer is needed, and both versions are
shown); the server's certificate has changed; or the Keychain refused the key.
A key that lacks import's permissions is not saved from here; when it holds
asset.upload and asset.read, the sheet says it can be saved from **File ▸
Publish…** instead. Choosing such a server as the source shows **Can't Import
from ‹name›** with the permissions to add, and imports nothing. A server that
passes is saved and becomes the source. The app asks the server
not to compress its answers and refuses any answer that comes compressed: if a
reverse proxy in front of Immich compresses answers even when not asked to, the
server is reported as not looking like an Immich server (and, while browsing,
its answer as one that could not be read); set the proxy to compress only for
clients that ask for it, which is the usual setting. Only add servers you
trust: macOS may decompress part of a compressed answer before the app can
refuse it, so a hostile server can still make the app use a lot of memory
(up to a few gigabytes) for each answer.

Two things are asked before a key is sent. An `http://` address is allowed
only for a server on your local network (a private address such as
192.168.x.x or 10.x.x.x, a `.local` name, or a name without dots), and only
after you tick **Send my key and photos without encryption** under the notice
that says the connection is not encrypted; any other `http://` address is
refused. The app judges the name you typed, not where it leads: a name without
dots counts as local even if your network's settings send it elsewhere, so
use `http://` only for a server you know is on your own network. Such a
server stays marked **Not encrypted** in the window's subtitle and the
options. An `https://` server whose certificate macOS does not trust
(a self-signed one, or one from your own authority) shows its certificate:
who it is issued to and by, its dates and its SHA-256 fingerprint. Compare
the fingerprint with your server's; **Trust Certificate** makes this Mac
accept that exact certificate, and only it, for this server (neither button
is the default, so Return does nothing; Esc or **Back** returns to the form).
If the server later presents another certificate, connecting fails with
**The server's certificate has changed**, and **Review Certificate…** shows
the old and new fingerprints for you to trust the new one; an import never
asks in the middle. There is no setting that turns certificate checking off.
macOS may ask once whether the app may reach devices on your local network.

Choosing a server checks it again (**Connecting to ‹name›…**). The import
window contacts a server only when you choose it, press **Add**, **Save**,
**Try Again** or **Rescan**, save it from **File ▸ Publish…**, or finish an
import from it. The grid lists your own photos, newest first: images
only, never videos, archived, hidden, locked or trashed photos, and never a
partner's photos or other people's photos in an album you share. More load as
you scroll near the end (**Loading more photos…**). The **Album** pop-up
chooses All Photos or one of your albums (with the number of items the
server gives for it, which can include videos and other people's photos), and
**Date Range** shows only
photos taken between two days, either end open. Nothing is checked when a
server opens: check photos as for a card, or **Select All** (⌘A), which takes
the photos loaded so far (the subtitle says, for example, **250 selected ·
250 loaded**). A photo already imported from this server, or published to it
from this library, is marked **In Library** and can't be checked, so it is
never downloaded again, even after you remove the server and add it again at
the same address (its tooltip says which); a server at a new address is a new
server to the library. A photo edited in Immich carries
an **Edited** badge: the original is what is imported, never the server's
edit.

The options inspector starts with a **Server** section (name, address,
Immich version, how the connection is protected, **Edit Server…**). The
**Project name** starts as "‹server name› - ‹album or All Photos›" and is
plain text you can change. With **Add to** set to **New Project**, a project
that already has that name (exactly, letter case included; extra spaces in the
field don't count) gets the photos instead of a second one being made, so
importing All Photos again goes into the same project and each album keeps its
own. A line under the field says so while the name matches: **Adds to the
existing project with this name.** If several projects share the name, the
oldest is used, and it keeps its folder for Show in Finder. Choosing a project
in **Add to** puts the photos in it, and the field is hidden (and with it the
line). A card or folder import set to **New Project** still always makes a new
one. There is no After Import section, since importing never changes or
deletes anything on the server. **Import N Photos** downloads each
original under a hidden temporary name, checks its size and the SHA-1 the
server gave, and moves it into place under your file name template; a
download that does not match is discarded. A photo in an Immich external
library is checked by its size only, since Immich's checksum for it can be of
its path rather than its content (Activity says how many were); one whose size
the server doesn't give is not imported. Photos whose content is already
in the library are not imported again. Imported photos are ordinary photos
in that project, each remembering which Immich photo it came from. A
description and a star rating from Immich are added to a new photo when it
has none of its own, and then follow the usual sidecar rules. Of a Live
Photo only the still is imported. **Stop** (⌘.) ends the downloads and keeps
what finished. If the server stops responding (after three more tries,
**Waiting for “‹name›”…**), rejects the key or presents another certificate,
the import stops, keeps what finished, and one alert says why. A server that
answers a download with an error that may pass is asked for that
photo three more times, after 2, 10 and 30 seconds (longer, up to a minute, if
the server asks for it). These errors are too many requests (429), a timeout
(408) and an internal error (500). If the server still says there are too many
requests, or the request still times out, the import stops there too, names the
photo and asks for none of the rest. An internal error can be about one photo,
so that photo is listed as not imported and the import goes on; it stops only
if the next photo it asks for ends in an internal error too. If the same photo
stops the import again, deselect it and import the others. A photo
deleted on the server during the import is listed and the rest go on.
Activity in the library window lists what was imported, what was already in
the library, the Live Photo videos left out and each photo that could not be
imported, with the reason. **Edit Server…** changes the name, address or key
(an empty key field keeps the stored key). Changing the address of a server the
library has imported from or published to shows, under the address, **Photos
imported from or published to the old address won't be recognized at the new
one.**: nothing is carried over, and typing the old address back restores
them. Saving only a new name changes the name and nothing else, even if the
server's address or certificate was changed in another sheet meanwhile. If the
server you are editing was removed while its sheet was open (from the other
window), **Save** and **Trust Certificate** save nothing and keep no key for it:
the sheet closes, and the server stays removed. When the server the window
shows is saved again from **File ▸ Publish…** (**Edit “‹name›”…**, **Edit
Server…** or **Review Certificate…**), the window follows it, whether it is in front, behind or closed: a new name shows
in place, and a new address or certificate reloads the server as if you had
chosen it again (the selection, album, date range and a typed project name
go); a key saved for a new address is never sent to the old one. An import
running from that server finishes on the address it started with, and the
window follows when it ends. If a server's sheet is open in each window and
one saves a new address or certificate, **Save** or **Trust Certificate** in
the other, with its key field empty, sends and saves nothing: the sheet closes
and the server shows as saved (from **Publish…**, the publish sheet comes back
with it chosen and checks it again). If the other save arrives while this
sheet is already checking, the check finishes against the address it started
with, using the key saved for that address, and nothing is saved. A new key
saved elsewhere during a check also stops this sheet from saving.
**Remove Server…** asks first, then deletes the key from the Keychain
(it still works on the server until you delete it in Immich), along with the
server's folder map and publishing choices; every photo already imported
stays, and so does the record of what was published. If the
Keychain won't delete the key, nothing is removed and an alert says so; try
again, or delete the key in Immich. If a server's albums can't be read, the
photos are still listed and Activity says so; **Rescan** tries again. The
standalone importer has no servers.

### Adding photos without copying

Choose **File ▸ Add Folder Without Copying…** (⇧⌘I) to add photos where they are, without
copying: pick a folder. Photos in it and its
subfolders (CR3, CR2, NEF, ARW, DNG, RAF, ORF, RW2, HEIC, JPEG, TIFF, PNG) and
videos (MOV, MP4, M4V) are
added to a new project named after the folder. Files already in the library
(same content anywhere in it) are skipped, and so are files already imported
from the same place. Originals are never moved, copied or modified. A subfolder
that can't be read is left out. Activity names it and counts it as
one under "Could not import", however many photos it holds. To include them,
give yourself access to it in the Finder and add the folder again; files
already in the library are skipped.

You can also drag one or more folders from Finder onto the browser (grid or
loupe) or the sidebar's Projects list. Each folder is imported the same way, in
place, as its own project named after it; several import one after another,
with the folder and its place in the batch shown in the toolbar's Activity item. Folders
dropped, or chosen with **Add Folder Without Copying…**, while an import runs join the queue. Files and packages among the
dropped items are ignored (Activity says how many), and a folder inside
another dropped folder is imported with it. A project of the same name already
in the library is left alone: the import makes a new project holding only the
photos the library does not have yet, and a folder with nothing new makes none.

### Videos

**Videos** (MOV, MP4, M4V) are catalogued like photos by both kinds of import
(in the import window, **Show Videos** in the Selection menu or the View menu
lists them): their poster frame is the
thumbnail, the grid shows their length, and the loupe plays them (Space, or
**View ▸ Play / Pause**, plays and pauses; the arrow and culling keys still move between and rate items, a
double-click on the picture goes back to the grid, and a right-click or
Control-click on it shows the rating, flag, label, keyword and album commands,
**Trim…**, **Reset Trim**, **Show Original** / **Show Adjustments** and
**Remove Look** for a video with a look, **Play** / **Pause** and **Show
Grid**). They
take ratings, keywords, albums and sidecars, can be trimmed (see
[Trimming a video](#trimming-a-video)), given a look (see
[Video looks](#video-looks)), given other sound (see
[Video sound](#video-sound)), duplicated and exported. A video has no color
or tone sliders of its own: its color comes from its look, and the only
sliders for a video are its sound's volumes.

In the grid, each video is marked **4K**, **HD** or **SD** in the
bottom-left corner of its thumbnail, by its size: 4K from 3840 pixels on the long side (or 2160 on the
short side), HD from 1280 (or 720), SD below that. Portrait and landscape
clips are treated alike, an 8K clip is marked 4K, and the mark shows at every
thumbnail size and for videos whose disk isn't connected. VoiceOver says it
after "video".

Select a video and the Info tab shows its **Format** under Size: resolution,
frame rate, video codec and audio codec, as in `4K/60p HEVC/AAC`. 4K, 1080 and
720 are named; other sizes show their pixels (`2560×1440`). The 23.976, 29.97,
59.94 and 119.88 rates keep their decimals and other rates are rounded, so a
slow-motion clip shows the rate it was stored at (`240p`). A video without
sound says **no audio**, and one with several audio tracks shows the first
one's codec and how many more there are (**+1 audio track**). Whatever the
file doesn't say is left out. An HDR video also has an **HDR** row naming its
kind: **HLG**, **HDR10** or **Dolby Vision** (an iPhone's HDR clips are usually
Dolby Vision). Both rows are read from the original file each time you select the
video, so they describe it as recorded, whatever its trim, look or sound, and
they aren't shown while its disk isn't connected.

### Trimming a video

A video in the loupe can be trimmed: the original file is never changed, the
trim is kept in the library like a photo's adjustments, and only the trimmed
part plays and is exported. Its timeline, times and length in the loupe are
those of the trimmed part; the caption says **Trimmed to 0:04 of 0:10** so a
short result isn't taken for a short original, and the grid shows the trimmed
length with a mark after it (its tooltip and VoiceOver say "Trimmed"). The
thumbnail is a frame from inside the trimmed part. Play at the end starts again
from the in point.

- **Trim…** (**Adjust ▸ Video ▸ Trim…**, ⌘T, the **Trim…** button in the
  Adjust tab, or the loupe's right-click menu) shows the whole clip with the
  system's trim handles at the current in and out points, so a trim can be
  widened as well as narrowed. Drag the handles, then click **Trim** (or press
  Return) to keep them, or **Cancel** (Esc) to change nothing; Space plays and
  pauses. Handles at both ends give the whole clip back. While the handles are
  up every key and click is theirs: the rating, flag and label keys, Duplicate,
  Export, Publish and Remove from Library are off. Moving to another photo,
  closing the loupe, entering review or undoing a trim cancels it. From the
  grid, **Trim…** opens the focused video in the loupe and shows the handles.
- **I** (**Adjust ▸ Video ▸ Set In Point**) starts the video at the frame on
  screen; **O** (**Set Out Point**) ends it after that frame. The playhead stays
  where it is, and a playing video keeps playing. Since only the trimmed part
  plays, I and O can only narrow it; the shortest trim is one frame.
- **Reset Trim** (the menu, the right-click menu, or **Reset** in the Adjust
  tab) gives the whole clip back. **Adjust ▸ Reset All Adjustments** never
  resets a video's trim.

Points fall on the video's own frames, including phone videos whose frame rate
varies, so what you see at the in point is the first frame of the export. Each
change is one step of **Edit ▸ Undo** and an entry in History ("Trim", "Set In
Point", "Set Out Point", "Reset Trim"). The Adjust tab's **Trim** section shows
**In**, **Out** and **Duration** as minutes, seconds and hundredths. For a
video whose original is offline it says "Original Offline", and for one whose
edits were made by a newer version of the app it says "Can't Edit This Video":
the loupe plays the whole original, nothing is written over, and an export of
it fails rather than drop the edits.

### Video looks

A video can have a **look**: the color and tone of a preset, or a LUT. Like a
trim it is kept in the library and the original is never changed; the loupe
plays it, trim mode shows it, the thumbnail shows it, and the export is what
the loupe shows. A video has one look at a time: a preset or a LUT replaces the
whole look (the trim and sound stay), and a look has no sliders of its own: to
change it, apply another preset or LUT.

- **Presets** (the Adjust tab's **Presets** heading, or **Adjust ▸ Apply
  Preset**) apply to the video in the loupe, and in the grid to every selected
  photo and video, offline ones too, as one undo step. Photos take the preset
  as always; a video takes its White Balance (Temperature and Tint, as
  changes), Light, Presence, Tone Curve, Color Mixer, Black & White, Color
  Grading and LUT, at the preset's values. What a video can't take
  is named in Activity and under the look: "Videos skipped: Sharpening,
  Grain." (Sharpening, Noise Reduction, Lens, Vignette, Grain, a white
  balance set in Kelvin or by a named light, **White Balance (Kelvin)**, or
  set to Auto, **White Balance (Auto)**). A preset with nothing a video can
  take leaves the video as it was and says so ("“Name” has nothing that
  applies to video."); photos in the selection still change. A video whose
  edits a newer version of the app made is left as it is, and Activity only
  counts it ("1 video was left unchanged: its edits can't be changed in this
  version."); what videos skipped is named only when a video took the look.
  **Apply
  Preset** is in the grid's and the loupe's right-click menus for videos too.
  With a video focused the presets are listed by name (the view switch is
  dimmed, and your choice of Thumbnails comes back with the next photo); a
  row's tooltip lists only what a video takes, and the row of the preset the
  video's look came from has the check mark. Hovering a preset doesn't
  preview it on a video, and a preset can't be saved from one.
- The Adjust tab's **Look** section, under **Presets**, names the look
  ("Preset: Name", "LUT: Name", or **No Look**). **Choose LUT…** opens the
  LUT browser, which previews each LUT on the video's thumbnail frame without
  its look; click a LUT and **Apply**, or double-click it, to make it the look,
  at full strength. Each time the browser opens, no LUT is picked until you
  click one. **Remove Look** (also the arrow at the right of the Look
  heading, the browser, and **Adjust ▸ Video ▸ Remove Look**, which in the
  grid acts on every selected video as one undo step) plays and exports the
  video without a look again.
- **Show Original** (**View ▸ Show Original**, `\`, or the section's button,
  which then reads **Show Adjustments**) shows the video without its look,
  with the same trim and at the same moment; the caption says **Original**.
  It ends when the look changes, when you move to another item, and when you
  start **Trim…**, so the trim handles show the look; it is dimmed while they
  are up (a look can still be applied or removed then). It works in review
  too.
- An HDR video plays in HDR without a look; with one it is shown and exported
  in standard dynamic range (SDR), so the picture dims when the look goes on.
  The Look section says so: "Shown and exported in SDR while it has a look."
  **Show Original** on an HDR video shows its SDR export without the look, so
  the look is the only difference.

The grid's mark after the length says what was done to a video in its tooltip
and to VoiceOver: "Look applied", "Trimmed" or "Trimmed, look applied". Each
change is one step of **Edit ▸ Undo** and an entry in History ("Apply Preset"
and the preset's name, "LUT", "Remove Look"). A busy look (Clarity,
Dehaze, Shadows and Highlights) may drop frames while a 4K video plays, never
the look; a paused frame is always the full picture.

### Video sound

A video's sound can be kept, removed, replaced or mixed with one audio file.
Like a trim it is kept in the library and the original is never changed; the
loupe plays the sound as it will be exported. The Adjust tab's **Audio**
section, under **Trim**, has two controls:

- **Original Sound** (also **Adjust ▸ Video ▸ Original Sound**) plays and
  exports the video's own sound; uncheck it to remove that sound. Its
  **Volume** slider sets its level, from 0 to 100%. A video with several sound
  tracks has them all at that one level, as QuickTime Player plays them. A
  video without sound says "This video has no sound."
- **Add Audio File…** (also in **Adjust ▸ Video ▸**) adds one audio file
  (WAV, AIFF, M4A, MP3 or another file macOS can play). A new file starts at
  100% and leaves **Original Sound** and its volume as you set them: the two
  play together unless you have unchecked it, so uncheck it to hear only the
  file. The file has its own **Volume** slider; **Replace…** (**Adjust ▸ Video
  ▸ Replace Audio File…**) swaps it for another, and **Remove** (**Adjust ▸
  Video ▸ Remove Audio File**) takes it away. The file starts at the in point
  and stops at the out point; a file shorter than the trim is followed by the
  original sound only, or silence when that is off. There is no start offset,
  looping or fade.

| Original Sound | Added file | Result |
|---|---|---|
| on | none | the video's own sound (the default) |
| off | none | no sound: the export has no sound track |
| off | yes | only the file |
| on | yes | both, each at its own level |

The library keeps its own copy of an added file, as it does for LUTs, so
moving, renaming or deleting the file, or ejecting its drive, changes
nothing. A file that can't be used is refused with the reason, and the
video is unchanged: one that can't be opened, one that isn't sound macOS can
read, one with no sound, one whose sound stops before its end, one whose sound
is kept in other files (a QuickTime reference movie), or one larger than 2 GB.
If the library's copy itself is gone (deleted from the library's folder), the
Audio section says "This file is missing from the library. Replace or remove
it to export the video."; the loupe plays without it, and adding the same file
again with **Replace…** puts it back. The controls wait while a file is being
copied; if you move to another item before it is ready, it isn't added and
Activity says so.

The player's own volume and mute buttons are for listening only: they never
change the levels kept for the video or its export. While the trim handles are
up (**Trim…**) the loupe plays the video's own sound without the added file,
since its start is what is being moved. Each change is one step of **Edit ▸
Undo** and an entry in History ("Original Sound", "Original Volume", "Add
Audio", "Replace Audio", "Added Volume", "Remove Audio"); a slider makes one
step per drag. The grid's mark after the length says "Audio changed" in its
tooltip and to VoiceOver (after "Trimmed" and "look applied" when they apply).

<!-- /book -->

<!-- book: library-only -->

## Browsing and culling

### Keyboard shortcuts

| key | grid | loupe |
|---|---|---|
| arrows | move selection (⇧ extends) | ← → previous / next photo |
| Home, End, Page Up, Page Down | jump | first / last photo |
| Return, Space, double-click | open the loupe | back to the grid (Space plays and pauses a video) |
| Esc | | cancels picking a fringe color, else hides the fringe or sharpening map, else leaves review, else back to the grid |
| F | review the focused photo | enter or leave review |
| S | compare the one or two selected photos side by side | compare the photo with another, or stop comparing |
| A | | while comparing, make the other photo the active one |
| - and = | | while picking a color, pixel magnifier zoom out / in |
| Z, click | | toggle fit / 100% at the clicked point (⌥-scroll and pinch zoom too; drag pans) |
| `\` | | show the original, or the adjustments again (**View ▸ Show Original**; a video: without its look) |
| C | crop the focused photo in the loupe | start or finish cropping (**Adjust ▸ Crop**) |
| H | | edit spots, or finish (**Adjust ▸ Spots ▸ Edit Spots**) |
| V | | while editing spots, hide or show the spot overlay |
| 0–5 | set rating | set rating |
| [ and ] | lower / raise rating | lower / raise rating |
| P, X, U | pick, reject, clear flag | pick, reject, clear flag |
| ⌥1–⌥7, ⌥0 | color label red…gray, clear | color label |
| ⌘= and ⌘− | thumbnail size | zoom in / out |
| ⌘Return | switch grid / loupe | switch grid / loupe |
| ⌥⌘B | | show / hide the film strip |
| ⌥⌘3 | | show / hide the History panel (**View ▸ Show History**) |
| ⇧⌘A | keep only the focused photo selected | |
| ⌘. | stop the newest export, folder add, import or merge (**File ▸ Stop Export**, **Stop Adding Folders**, **Stop Import** or **Stop Merge**) | same |
| ⌘K | add keywords | add keywords |
| ⇧⌘K | suggest keywords (**Photo ▸ Suggest Keywords**) | same |
| ⌘F | search (**Edit ▸ Find ▸ Find…**) | back to the grid and search |
| ⇧⌘C, ⇧⌘V | copy adjustments, paste adjustments | same |
| ⌘[ and ⌘] | rotate left / right | rotate left / right |
| ⇧⌘E, ⌥⌘E | export, publish | same |
| ⌥⌘I | show / hide the inspector | same |
| ⌥⌘1, ⌥⌘2 | the inspector's Info tab, Adjust tab | same |
| ⌘0 | show or hide Activity (**Window ▸ Activity**) | same |
| ⌘I | import from a card or folder | same |
| ⇧⌘I | add a folder without copying | same |
| ⌘N, ⌥⌘N | new album, new smart album | |
| ⌫ | remove from the album on screen | |
| ⌘D | make a copy of each selected photo or video (**File ▸ Duplicate**) | make a copy of the photo |
| ⌘T | trim the focused video in the loupe (**Adjust ▸ Video ▸ Trim…**) | show the trim handles on the video |
| I, O | | set the video's in point at the frame on screen, its out point after it |
| ⇧⌘L | merge the selected photos into one (**File ▸ Merge to HDR…**) | |
| ⇧⌘R | show the originals in the Finder (**File ▸ Show in Finder**) | same |
| ⌘⌫ | remove from the library, after a confirmation (**File ▸ Remove from Library…**) | same |
| ⌘Z, ⇧⌘Z | undo, redo | undo, redo |

### Culling and filtering

Changes are saved to the catalog immediately. In the grid they apply to every
selected photo. **Photo ▸ Advance After Rating** moves on to the next photo after
each change. Rating and flag filters, the sort order and the search field are
in the toolbar (the Filter and Sort menu, and **View ▸ Filter** and **Sort
By**); each sidebar source keeps its own, and the source selected last is
selected again at launch. Photos that stop matching stay visible until the
filter changes, so they do not jump away while you cull.

The search field (⌘F) finds photos by file name (so `orf` or `heic` finds a
file type), camera, lens and keyword, by any part of the word. Every word must
match (`fujifilm 23mm`); a comma separates alternatives, so `canon, orf` finds
every Canon photo and every ORF file.
Return hands the keyboard back to the grid for culling and keeps the search;
Esc clears the search and hands the keyboard back too. **View ▸ Filter ▸ Clear
Filter** clears the rating and flag filters and the search.

### Activity

The toolbar's
**Activity** item (also **Window ▸ Activity**, ⌘0) is always there. It shows
imports, exports, merges and other work in progress, with **Stop**. When work
ends, or something needs saying, Activity keeps a message: the item shows a
number for the **unread messages**, or a triangle with an exclamation mark when
one of them is a warning. Opening Activity reads them, and a message posted
while it is open is read at once. The messages stay (the latest 20, a repeated
one moves to the top) until you **Clear** them, which leaves running work alone,
or quit: nothing is saved between launches. When the item is not in view (the
toolbar is hidden), **Window ▸ Activity** opens the list at the top of the
window; with it open, the command closes it. The command is dimmed while a sheet or
alert is up and in Review.

Changes are saved to the library as you make them. If one can't be saved (the
disk is full, for example), what the library holds is what counts: photos,
albums and keywords go back to what was last saved, an open photo or video
shows its saved edits again, and **Edit ▸ Undo** and **Redo** are cleared,
since their steps may be about changes that never happened. The History panel
is not affected. Activity says so in one warning, with the reason, however
many changes failed in a row. A change made after the failed one is still
saved.

### Review

**Review** (View ▸ Enter Review, F): the loupe on the focused photo with the
sidebar and inspector hidden, full screen, and the toolbar shown only when
the pointer reaches the top. Culling keys, arrows and Z keep working; ⌥⌘I
brings the inspector back. F or Esc puts the window back as it was and stays
in the loupe; Return or Space goes back to the grid.

### Comparing two photos

**Comparing two photos** (View ▸ Compare Side by Side, S): the loupe shows two
photos next to each other, each as the loupe shows it alone. Select two
photos in the grid and press S; the earlier one is on the left, and the one
you were on is the active one (see below). With one photo selected, or from
the loupe, S keeps that photo on the left and puts the next photo in the
source beside it (the previous one at the end). The photo beside it is then
the active one, so the arrow keys and the film strip choose the second photo
right away while the photo you came with stays put; press A to rate the
photo you came with. Videos and photos whose originals are offline can't be
compared, and neither can the RAW and the JPEG of one pair shown as two
items; an alert says why.

One photo is the *active* one: its side has a ring round it and its name is
bold in the caption line. Everything acts on it only: the rating, flag and
label keys, keywords, albums, Export, Show in Finder, the Info tab and the
window's title. **A** (View ▸ Switch to Right Photo / Switch to Left Photo)
or a click on the other photo makes that one active; that click does nothing
else. The arrow keys, Home and End move the active side to another photo
while the other side stays, skipping videos, offline photos and the photo on
the other side; so does a click on a film strip thumbnail, and a click on the
other side's thumbnail makes that side active. In the strip the active photo
is outlined as usual, and the other one is highlighted without an outline. With **Advance After Rating**
on, the active side moves to the next photo after each change, so you can
reject the weaker photo and get the next one in its place.

Zoom and position are linked: Z, a click, ⌘= and ⌘−, pinching, scrolling and
dragging on either photo move both to the same place at the same size, so two
frames of a burst line up at 100%. Zoom to Fit fits each photo to its own
side. ⌘= and ⌘− take both photos to the same size; a photo stops at its own
fit when the step would make it smaller than that, ⌘− goes on working until
both are fitted, and ⌘= takes them back up. **View ▸ Link Zoom and Position**,
or the link button in the middle of the caption line, turns that off so each
photo zooms and scrolls on its own; the app remembers your choice. Turning it
back on puts the other photo where the active one is. At 100% each photo is
sharp once its full-size picture has been rendered, a moment after zooming in
or moving to another photo.

Nothing is edited while comparing: the Adjust tab says so and offers **Stop
Comparing**, and the Adjust menu's editing commands, Show Original, the
History panel, Duplicate, Remove from Album and Remove from Library are off. S again (or
**Stop Comparing**) goes back to the loupe on the active photo, with the two
photos still selected in the grid. S once more brings the same two back as
they were: each on the side it was on, with the same one active. The app
remembers that until you go back to the grid.
Return, Space, a double-click or Esc go back to the grid. Review (F) works
while comparing and gives the two photos the whole screen, which helps on a
small display; Esc there leaves review first.

### Film strip

The loupe shows the current source's photos, filtered and
sorted as in the grid, in a row between the photo and the caption line, with
the photo on screen in the middle and outlined. Each thumbnail shows the
photo's flag and color label, and a mark for videos, offline photos and copies;
rejected photos are dimmed. Pointing at one shows its name, rating, flag and
label. Click a thumbnail to move to that photo, as the arrow keys do; the
strip centers on whatever photo the loupe moves to. Scrolling the strip
(trackpad, mouse wheel or scroller) only scrolls it and never changes the
photo. The **Film Strip** button at the end of the caption line, or **View ▸
Show Film Strip** / **Hide Film Strip** (⌥⌘B), shows and hides it; it is shown
at first, and the app remembers your choice. Drag the handle on its top edge
to make the thumbnails larger or smaller: when you let go it settles on the
nearest of five sizes, kept across launches and separate from the grid's
thumbnail size. Double-click the handle to go back to the largest size that
fits. The strip never takes more than a quarter of the loupe's height, so a
short window shows smaller thumbnails, which grow back with the window. Review
hides the strip and its button; leaving review brings them back. The video
loupe has it too.

### RAW+JPEG pairs

A RAW file and a JPEG or HEIC with the same name in the same folder are a
pair. **View ▸ Group RAW+JPEG Pairs** shows each pair once, as the RAW unless
**Photo ▸ RAW+JPEG Pair** says otherwise; its badge reads `RAW+JPEG` (the file on
screen first). Ratings, flags, labels, keywords and albums always apply to both
files. **View ▸ Show / Hide File Names** toggles the name and type badge under each
thumbnail.

## Organizing

### Keywords

⌘K opens a popover at the top of the grid or loupe that adds keywords to the
selected photos, completing from the keywords already in the library (↓ ↑ to
choose, Tab or Return to take one, Return to add, Esc to close). The inspector
(**View ▸ Show Inspector**, ⌥⌘I; **View ▸ Info** ⌥⌘1 and **Adjust** ⌥⌘2 pick the tab) lists the selection's keywords with counts
("dog, 12 of 30"), removes them, and shows file details. The sidebar lists every
keyword; click one to see its photos, or right-click to rename (renaming onto
an existing keyword merges the two) or delete it. Keywords, ratings and labels
embedded in files by other apps or the camera (IPTC, XMP) are read at import.

### Suggested keywords

After each import, Apple's on-device image classifier
looks at the new photos (nothing leaves the Mac) and the inspector shows what it
found as chips. Click one to add it to the selected photos it was suggested
for, or × to stop suggesting it for them. **Photo ▸ Suggest Keywords** (⇧⌘K)
analyzes the selection, for photos imported before, and shows the inspector's
Info tab with Keywords open, where the chips appear. The labels are generic
("dog", "beach", "sunset"), not breeds or places.

### Titles, descriptions and contact details

The inspector's **Info** tab (**View ▸ Info**, ⌥⌘1) shows the focused photo's
camera and lens, its exposure (shutter, aperture, ISO, exposure compensation,
focal length and flash), **Size**, **Captured**, **File**, **Folder** and
**Volume** (and a video's **Format**, see [Videos](#videos)), then the
selection's keywords and its metadata. Under **Metadata** are **Title**,
**Description**, **Alt text** (a short description read aloud by screen
readers, under 250 characters), **Extended description**, **Copyright** and
**Usage terms**. The **Contact** heading, folded at first, holds the creator's
details: **Creator**, **Job title**, **Address**, **City**, **State/Province**,
**Postal code**, **Country/Region**, **Phone**, **Email** and **Website**.

A field changes every selected photo, and the other file of a RAW+JPEG pair.
Where the selected photos differ it reads **Multiple values**, and it changes
them only if you type in it. Return, Tab or a click elsewhere saves; Esc puts
the text back; ⌥Return starts a new line in the longer fields. Each change is
one undo step. The values are kept in the library, written to the XMP sidecars
(see [XMP sidecars](#xmp-sidecars)) and into exports; while sidecars are turned
off in **Settings** ▸ **General**, the section says other apps won't see them.

### Albums and smart albums

The sidebar's Library section has built-in smart
albums (Last Import, Picks, Rejects, Unrated, No Keywords), and Dates lists
years and months by capture date, in the time zone each photo was taken in.
**File ▸ New Album…** (⌘N) makes an album, in the library or in a project,
optionally with the selected photos; drag photos onto an album (or a keyword)
to add them, and press ⌫ inside an album to take photos out (they stay in the
library). **File ▸ New Smart Album…** (⌥⌘N) opens the rule editor: match all
or any of rules on rating, flag, label, keywords, file type and name, capture
and import dates, project, camera, lens, serial number, ISO, aperture, shutter
speed, focal length, exposure compensation, flash, white balance, location,
artist, copyright and description, and whether the photo is a copy, with a live count. Right-click an album to
rename or delete it, or a smart album to edit or delete it. **View ▸ Sidebar
Sections** hides or shows the sidebar's Albums, Dates, Keywords and Projects
sections.

### Renaming a project or an album

Select it in the sidebar and choose **File ▸
Rename “‹name›”**, press Return while the sidebar has the keyboard, or
right-click it and choose **Rename**. Its name becomes a text field in place,
with the whole name selected: Return saves, Esc puts the old name back, and
clicking elsewhere saves too, as does folding or hiding the row away (its
section, its project, the sidebar). Spaces around the name are dropped, an empty
name is refused (the old one stays), and two projects, or two albums, may have
the same name. The name is the library's only, and no sidecar changes. A
project's folder on disk keeps its name (the row's tooltip still shows its
path). An album keeps its photos, and moves to its place in the list, which
is by name. Renaming is one undo step. A smart album is renamed in its editor
(**File ▸ Edit Smart Album…**).

### Copies

**File ▸ Duplicate** (⌘D, and **Duplicate** in the grid's and the
loupe's context menus) makes a copy of each selected photo or video, or of the
one in the loupe, so that one photo can have two or more treatments (color and black
and white, two crops) without importing its file twice. No file is copied: a
copy is another item in the library for the same original. It starts with the
original's adjustments, rating, flag, color label, keywords and albums as they
are at that moment, and from then on these are its own, as is its edit
history, which starts empty: changing the copy never changes the original, and
changing the original never changes the copy. A copy appears right after its
original (and after that photo's earlier copies) and becomes the selection; in
the loupe, the loupe moves to it. Afterwards it sorts by its own values, so
under **Sort By ▸ Rating** a copy rated differently moves away from its
original; by capture date and by file name the two stay together. Copies count
as photos in the window's subtitle and in the sidebar.

A copy is named after its original, the way the Finder names duplicates:
`IMG_0412 copy`, then `IMG_0412 copy 2`, `IMG_0412 copy 3`. The grid and the
film strip mark a copy with two overlapping squares at the top-right corner of its
picture, the loupe's caption shows a **Copy** badge, and the window title
shows the copy's name. The Info tab still describes the file, which is the
original's, and **Show in Finder** reveals that file. A copy can be duplicated
too; the result is one more copy of the same original. A video's copy takes
its trim, look and sound, and each can then be changed on the copy alone. For a
RAW+JPEG pair, Duplicate copies the one file the cell shows (the RAW, unless
**Photo ▸ RAW+JPEG Pair** says otherwise); the copy is not part of the pair, so
its rating, flag, label, keywords and albums are not shared with the other
file. Photos on a volume that is not connected can be duplicated. Duplicate is
dimmed while a crop is being edited (finish or cancel it first), and ⌘D acts
only while the grid or the loupe has the keyboard. All the copies of one
Duplicate are one undo step: **Edit ▸ Undo Duplicate** takes them away and
goes back to the originals, and Redo brings the same copies back. A copy's
values are kept in the library only: its rating, flag, label and keywords are
never written to a sidecar file, which holds the original's.

### Show in Finder

**Show in Finder** (**File ▸ Show in Finder**, ⇧⌘R, and the context menus of
the grid, the loupe and a video) reveals the originals of the selected photos,
or of the photo in the loupe, in the Finder: photos in one folder open one
Finder window with all of them selected, and photos in several folders open
one window per folder. A grouped RAW+JPEG pair shows its RAW; with **View ▸
Group RAW+JPEG Pairs** off, each file shows itself. Photos whose originals are
offline or no longer where the library has them are left out, and the
toolbar's Activity item says how many; when every selected photo is offline
the command is dimmed. While the sidebar has the keyboard, the same command
reveals the selected project's folder instead (also **Show in Finder** in the
project's context menu). It is dimmed, and left out of the context menu, for a
project that was not imported from one folder, whose folder is gone or on a
volume that is not connected, or whose folder is a whole card or disk: the app
never opens a volume itself.

### Removing photos from the library

**File ▸ Remove from Library…** (⌘⌫,
and the last item of the photo context menus) takes the selected photos, or
the photo in the loupe, out of the library. It asks first, and Return does not
confirm: click **Remove**, or cancel with Esc or ⌘.. The files and their
sidecar files stay on disk, unchanged; what goes is what only the library
holds: the photos' edits and edit history, and their ratings, flags, labels,
keywords and album memberships in the library. Keywords and albums themselves
stay, empty if need be. Removing either file of a RAW+JPEG pair removes both,
and the confirmation says how many files that makes. Removing a photo also
removes its copies (**File ▸ Duplicate**), and the confirmation says how many
go with it. Removing a copy removes only the copy: the original, its edits and
its file are not affected. Photos on a volume that
is not connected can be removed like any other. A removal cannot be undone,
and it empties Edit ▸ Undo, since earlier steps may be about photos that are
gone. The same files can be imported again later; they come in as new photos,
without their edits (ratings and keywords the app wrote to sidecars are read
back at import). ⌘⌫ removes photos only while the grid or the loupe has the
keyboard, so in a text field it deletes text as usual. While an import or a
folder add is running, the command is dimmed, and left out of the context
menus, until it ends; so is **Remove Project from Library…**.

### Removing a project

Select it and choose **File ▸ Remove Project from
Library…**, or right-click it. The project goes with all its photos, by the
same rule, and so do the albums and smart albums made inside it (the
confirmation says how many); albums of the library and of other projects stay,
without those photos. The folder, its files and their sidecar files stay on
disk. This cannot be undone either. *Remove* is the word for photos and
projects, whose files stay on disk; *delete* is for things that exist only in
the library (albums, smart albums, keywords, presets). File ▸ Delete stays
dimmed for a project.

### XMP sidecars

Ratings, flags, labels, keywords, creator, copyright, description,
usage terms and contact details are written to an `.xmp` file next to each
original a moment after they change (`IMG_0412.xmp`; a RAW+JPEG pair shares
one), so other apps can read them. Existing sidecars are edited in place and
keep everything other apps put in them. A sidecar that can't be read is left as
it is, and Activity says it could not be written. Sidecars present at import, or
`IMG_0412.CR3.xmp` ones, are read. Originals are never written, JPEG, HEIC and
DNG included. The library is the source of truth, but nothing another app
changed is overwritten: at launch, when a volume mounts and with **File ▸ Check
for Changes on Disk**, sidecars and originals changed outside the app are listed
under **Changed on Disk** in the sidebar's Library section, and the inspector compares the library's
values with the file's so you can keep either, or choose per field (keywords can
be merged). Writing can be turned off in **Settings** ▸ **General**.

### Offline photos

Photos on a volume that is not connected show an offline badge. Their cached
previews still display, and the app never removes them from the catalog by
itself (you can, with **File ▸ Remove from Library…**).

## Editing

### The Adjust tab

Photos are adjusted in the loupe, in the inspector's **Adjust** tab (**View ▸
Adjust**, ⌥⌘2). In the grid the tab offers **Open in Loupe** and lists the
presets, which apply to every selected photo. Adjustments are kept in the
library, never in the original; the loupe, thumbnails and exports show them.
The tab's headings start in this order: **Presets**, **Crop & Straighten**,
**Spots**, **Light**, **Tone Curve**, **Color Mixer**, **Black & White**,
**Color Grading**, **Details**, **Lens**, **Masks** and **Effects**. Click a
heading to fold or unfold it (the app remembers which are open); right-click it
for **Turn Off** or **Turn On**, **Reset**, **Collapse All**, **Expand All** and
**Reorder Sections…**.

You can put the headings in the order you work in. Choose **Settings** (⌘,) and
then **Adjust**, or right-click (or Control-click) a heading of a photo's Adjust
tab and choose **Reorder Sections…**, which opens the same page. Drag a name up
or down the list, or select it and click **Move Up** or **Move Down**; the tab
follows at once. **Restore Defaults** returns the starting order. The order
applies to every photo and library on this Mac, does not change how photos
look, and leaves a video's Adjust tab as it is.

A heading, and each group of controls under it, that you have changed shows a
check box (the LUT's is at the end of its own row, under **Effects**): uncheck
it to see the photo without those changes (your values are kept), check it to
bring them back. Changing a control turns its group back on.
The arrow at the right of a heading resets it. Drag a slider, or type a value
in the field beside it and press Return; double-click the slider or its name to
put it back to its default. Each drag, typed value or reset is one undo step
and one entry in [History](#history).

Above the headings, **Original** (`\`, or **View ▸ Show Original**) shows the
photo without its adjustments until you turn it off, and the ⋯ menu holds
**Copy Adjustments…**, **Paste Adjustments**, **Save Adjustments as Preset…**
and **Reset All Adjustments**. The histogram at the top of the inspector
follows the photo as you adjust it.

- **Light** has three groups. **White Balance**: **Mode** is **As Shot**,
  **Auto**, a kind of light (**Daylight**, **Cloudy**, **Shade**, **Tungsten**,
  **Fluorescent**, **Flash**) or **Custom**, and **Temperature** (in Kelvin)
  and **Tint** set it by hand. On a file that is not a raw, Mode is As Shot,
  Auto or Custom, and Temperature and Tint shift the colors from −100 to +100.
  **Tone**: **Exposure** (in stops), **Contrast**, **Highlights**, **Shadows**,
  **Whites** and **Blacks**, with [Auto Tone](#auto-tone) at its right.
  **Presence**: **Clarity**, **Dehaze**, **Vibrance** and **Saturation**.
- **Tone Curve**: a curve for **RGB** or for the **Red**, **Green** or **Blue**
  channel, drawn over the photo's histogram. Click to add a point, drag to move
  it, double-click to remove it; **Reset Channel** straightens the channel
  shown.
- **Color Mixer**: choose one of eight colors, **Reds** to **Magentas**, from
  the row of swatches, and change its **Hue**, **Saturation** and
  **Luminance**. A filled swatch has changes.
- **Black & White**: see [Black & White](#black--white).
- **Color Grading**: **Shadows**, **Midtones** and **Highlights** each have a
  color wheel (drag in it to set the hue and how much of it) and a
  **Luminance** slider; **Balance** favors the shadows' or the highlights'
  color, and **Blending** sets how much the three ranges overlap.
- **Details**: **Sharpening** (**Amount**, **Radius**, **Detail**, and
  **Masking** with its [Sharpening Map](#sharpening-map)) and **Noise
  Reduction** (**Luminance**, and **Color** on raw files; see
  [Machine learning noise reduction](#machine-learning-noise-reduction)).
- **Lens**: see [Lens](#lens), [Color Fringes](#color-fringes) and
  [Color Alignment](#color-alignment).
- **Masks**: see [Masks](#masks).
- **Effects**: **LUT** (see [LUTs](#luts)),
  **Vignette** (**Amount**, negative for darker edges and positive for lighter
  ones, **Size** and **Roundness**) and **Grain** (**Strength**; how much in
  the **Shadows**, **Midtones** and **Highlights**; **Roughness**, **Color**
  and **Size**). Grain is easiest to judge at 100% (`Z`).

A video has its own Adjust tab: see [Trimming a video](#trimming-a-video),
[Video looks](#video-looks) and [Video sound](#video-sound).

### Crop and straighten

Under the Adjust tab's **Crop & Straighten** heading, **Crop** shows
the whole photo in the loupe under a crop frame with a rule-of-thirds grid: drag
inside the frame to move it, a corner or an edge to resize it, and outside it to
straighten. The buttons under it hold the frame to 1:1, 3:2, 4:3 or 16:9 (pick
the same one again to swap portrait and landscape) or free it; the arrows turn
the frame a quarter turn; the **Straighten** slider tilts it up to 45° either
way, over a finer grid, and the image grows so it always fills the frame.
**Done** (or Return, or `C` again) saves the crop as one undo step and folds
the heading; Esc cancels. `C` (**Adjust ▸ Crop**) starts cropping, from the
grid too. **Adjust ▸ Reset Crop** (or the heading's reset button) gives the photo
in the loupe its own frame back, without turns or straightening, as one undo step. **Adjust ▸ Rotate Left / Right** (⌘[ / ⌘]) and the heading's arrows,
outside a crop, turn the photo at once as one undo step; in the grid they turn
every selected photo. **Auto Tone**, **Reset All Adjustments** and **Paste
Adjustments** also act on every selected photo in the grid, as one undo step;
videos are left out, and Activity says how many. **Apply Preset** acts on the
selected videos too, as their look (see [Video looks](#video-looks)). Moving to another photo keeps the crop. **Copy Adjustments…** carries the
crop when **Crop & Straighten** is checked (it starts unchecked), and pastes it
as it is, whatever the other photo's size or shape; presets never do. Photos shot at 1:1, 3:2 or 16:9 on a camera
with a 4:3 sensor show the camera's crop; on Olympus, OM System and Panasonic
raw files, cropping starts from that frame over the whole sensor, so it can be
widened. Other raw formats are cropped within the frame their decoder gives.

### Auto Tone

**Auto Tone** sets **Exposure**, **Highlights**, **Shadows**, **Whites** and
**Blacks** from the photo, as a starting point: it lifts what is too dark only
part of the way, so deep shade still looks like shade and a dark photo stays a
dark photo, and it tries to hold the highlights where they are. It checks its
values on a small copy of the photo with all your other
adjustments applied, and pulls **Exposure**, **Highlights** and **Whites** back
until, apart from a small allowance, no part of the picture that was not blown
out becomes so. The check is made on the small copy, so a tiny bright detail,
such as a speck of reflection, can still be blown out. Press the
magic-wand icon at the right of **Tone**, under the Adjust tab's **Light** heading, or
choose **Adjust ▸ Auto Tone** (also in the grid's context menu, and in the
toolbar from View ▸ Customize Toolbar…). **Contrast** and every other heading
are left alone. It replaces those five values, including ones you set by hand,
and turns **Tone** back on if it was off. **Undo** (⌘Z) brings the
old values back as one step. In the grid it works on every selected photo,
each measured on its own, with progress and **Stop** in Activity, as one undo
step. Pressing it again gives the same values. A photo that is almost all
black or almost all blown out has nothing to measure, and a photo whose other
adjustments blow it out however far the values are pulled back has no values
that pass the check: Auto Tone leaves either as it is and adds no undo step (in
a selection, the other photos are still changed).

### Spots

**Spots** (folded until first used) removes dust
specks and small blemishes. **Edit Spots** (the heading's button, `H`,
**Adjust ▸ Spots ▸ Edit Spots**, the loupe's context menu, or a toolbar item
from View ▸ Customize Toolbar…) turns the tool on in the loupe: the pointer
becomes a crosshair with a ring the size of the next spot. **Finish Editing
Spots** (the same item while the tool is on, or the button again) turns it
off. A click on the
photo adds a spot there, picks a clean area nearby to copy from (its
**source**, never overlapping the spot or another spot, inside the photo, and
inside the crop when it can), selects it and shows the source as a ring with
a cross and an arrow to the spot. Each spot is **Heal** (the copied texture
takes on the tone and color around the spot) or **Clone** (the source copied
as it is), shown as a solid or a dashed ring; **Size** (the radius, in
percent of the photo's longer side), **Feather** (how much of the edge fades)
and **Opacity** set it. The controls change the selected spot, or the next
one when none is selected ("New spot" above them says which); new spots
start with the values last set. Drag inside a ring to move the spot (its
source moves with it), the small handle on the selected ring to resize it,
and the source ring to copy from somewhere else; the source stops at its own
spot and at the photo's edge. **Choose Source Automatically** (Adjust ▸ Spots
and the ⋯ menu) picks a fresh source for the selected spot, the same one a
new spot there would get. ⌥ and the arrow keys move the selected spot, ⌥⌘
and the arrows its source, one screen point at a time (⇧ for ten); Delete
(⌫) deletes it, while Remove from Album waits until no spot is selected.
**Select Next / Previous Spot** step through the spots in the crop. `V`
(**Adjust ▸ Spots ▸ Hide Spot Overlay**, or the eye beside the trash button)
hides the rings to judge the result; then every click adds. Esc deselects the spot, then turns the tool off; moving to another
photo, cropping, review and comparing turn it off too. Every change is one
undo step and a History entry (Add Spot, Move Spot, Resize Spot, Move Spot
Source, Change Spot Mode, Choose Spot Source, Delete Spot…). The heading's
check box turns all spots off to compare and back on (Turn Off / On Spots),
and its reset is **Delete All Spots**. A photo holds up to 100 spots: at the
limit a click beeps, the heading says so and the loupe's caption shows
**Spot Limit**; delete one to add another. If no clean area fits (a very
large spot), nothing is added and the heading says why. Spots are fixed
before every other adjustment and the crop, so they stay on the same
content when the photo is cropped or turned later, and they show in
previews and exports.
<!-- book: not-in-book -->
`photocli render` shows them too.
<!-- /book -->
Presets leave spots out and never
change a photo's own. **Copy Adjustments…** copies them when **Spots** is
checked (it starts unchecked), and Paste Adjustments then replaces the spots,
and whether they are turned on, only on photos of the same size as the one
they came from (the photo's own pixels, turned as the camera recorded it; a
portrait and a landscape shot differ). The others keep their own spots, and
Activity says how many. A photo whose size can't be read keeps its own spots
too: its original is offline or unreadable, or the original of the photo the
spots came from is (that photo is measured when you paste, not when you copy).
Activity says how many of those, in a line of its own after the one for
photos of another size. Pasting Spots onto many photos first measures them,
with progress and **Stop** in Activity (⌘Z pressed while that runs undoes the
change before the paste, and the paste still lands after it; press **Stop**
instead); pasting onto one photo measures it as it saves, so in the loupe ⌘Z
right after undoes the paste (in the grid, as with any paste there, a ⌘Z in
the first instant can still undo the change before it). On a slow card or
network share that one-photo measuring has no **Stop** and can hold up saving
and moving to the next photo for a few seconds. Duplicate gives the copy the
original's spots, then each has its own. Spots are per file (the two files
of a RAW+JPEG pair have their own) and never go into sidecars. Adding a spot
needs a click or a touch; everything after that can be done from the
keyboard and VoiceOver, where each spot on the photo is a button with
actions. Many spots slow the loupe down: with about 90, a drag at 100%
shows a frame about every 50 ms.

### Masks

**Masks** (the Masks heading, in the loupe) limit an adjustment to part of
the photo. **New Mask** (the heading's shape buttons, or **Adjust ▸ New
Mask**) makes a mask from a shape: **Linear Gradient**, **Radial Gradient**,
**Brush**, **Luminance Range** or **Color Range**, or something found in the
photo (see [Masks from the photo](#masks-from-the-photo)). **Add to Mask**
combines more shapes with the selected mask; each shape's pop-up sets how it
combines (**Add**, **Subtract** or **Intersect**), its **Invert** button turns
it around, and **Remove from Mask** takes it out. The mask's **Amount** scales
it, and the sliders below it (**Exposure**, **Contrast**, **Highlights**,
**Shadows**, **Whites**, **Blacks**, **Temperature**, **Tint**, **Vibrance**,
**Saturation**, **Clarity**, **Dehaze** and **Sharpness**) apply only inside
it.

- **Gradients** are placed with their handles on the photo: a linear gradient's
  two ends and the band it fades over, a radial gradient's center, size and
  outline. **Feather** softens the edge.
- **Brush**: **Paint** (then **Done Painting**) paints into the mask by
  dragging on the photo, and the eraser button erases instead. **Size**,
  **Feather**, **Flow** and **Density** set the next strokes.
- **Luminance Range** selects tones between **Lower** and **Upper**, with
  **Smoothness** at the ends. **Color Range**: **Pick Colors**, then click the
  photo on each color to add it (**Done Picking** ends); **Tolerance** widens
  or narrows the range.

Masks apply in their list's order. Click a mask's name to select it (its
handles show on the photo), double-click it to rename it, and use its check
box to turn it off and on. Its ⋯ menu has **Rename**, **Move Up**, **Move
Down** and **Delete**. The eye button at the right of the heading (**Adjust ▸
Show Mask Overlay**) shows the selected mask in red. A photo holds up to 32
masks, each combining up to 16 shapes. Presets and **Paste Adjustments** leave
masks out; a copy made with **File ▸ Duplicate** starts with its original's.

### Masks from the photo

The wand button at the end of the shape buttons
(or **Adjust ▸ New Mask ▸ Subject, People, Background**) finds
something in the photo on your Mac, with nothing sent anywhere, and makes a
mask of it, named after what it found. **Subject** selects what stands out,
every instance of it as one region. **People** selects every person it finds,
**up to four**: in a crowd the others are left out, and the row says
"4 people found, the most that can be selected. Others in the photo may be
left out." **People can also select
something that is not a person**: a close-up of a flower was selected as a
person during testing, and there is no setting for how sure it must be;
remove the component, or subtract another shape from it. **Background** is
everything except the subject: the Subject result turned around, so with no
subject found it selects nothing rather than everything; Invert on a
Background component selects the subject again. A new Subject or
People mask starts at +0.3 EV and a Background mask at −0.5 EV, and the red
overlay shows the new mask for a moment. The same button in the **Add to
Mask** row adds Subject, People or Background to the selected mask.

These components combine and invert like any other. They have no Feather
or refine control: to fix an edge, add or subtract a gradient, a brush or a
range. The photo is looked at once, at a reduced size, with no adjustments
other than Distortion, and the result is fitted to the photo's edges when it
is shown, so very fine detail such as hair or a fence can come out rough.
While it looks, a line says "Detecting…"; **Cancel** stops it, and so does
moving to another photo: nothing is added. Changing or removing a component
while it looks again stops that too. When the result arrives the mask
or component is added as one undo step and one History entry.

Each component's row says what it found ("1 subject found."). If nothing is
found the row says so and the component selects nothing, so the photo is
unchanged. If detection fails, or this Mac can't do it, or the saved result
is missing from the library, the row says why and shows **Update**. The
result is **saved with the photo** and is never found again on its own, so
it looks the same after you reopen the library, on another Mac, or after a
macOS update; looking again can give a slightly different result.
**Update** (**Adjust ▸ Update Detection**, the row's button, or the mask's ⋯
menu) looks again and replaces the saved result; it is one undo step, and
Undo brings back the earlier result without looking again. If Update fails,
the earlier result keeps applying and the row says so, with Update to try
again. While cropping, detecting and Update wait until you finish. Masks from the
photo are left out of Copy Adjustments… and of presets; a duplicate
starts with its original's result and is then independent, and the two files
of a RAW+JPEG pair each have their own. They are for the loupe, one photo at
a time. Saved results nothing refers to any more (after Update, Undo or
removing photos, once the History no longer has them) are removed from the
library the next time it opens.

**Masks from the camera.** Some photos carry data the camera itself
recorded: iPhone Portrait photos mark the person or subject, skin, hair,
teeth and glasses (photographers call these mattes). When the photo in the
loupe has any, the wand button's menu (and **Adjust ▸ New Mask**) adds a
**From the Camera** group with the ones it has: **Portrait Subject, Skin,
Hair, Teeth, Glasses**; the same button in the **Add to Mask** row adds one
to the selected mask. Other photos, raws and exports show no such group.
These work like Subject and the other masks from the photo: they combine,
invert and follow the crop. A new one starts at +0.3 EV. They are read from
the original when the photo shows, nothing is detected, so there is nothing
to Update, and the row says **From the camera.** If the camera marked
nothing, or only a faint trace, the row says so and the mask selects
nothing; if the photo no longer has the
data, or the original can't be read, the row says that. When a camera mask's
data can't be read (the file is damaged, or its disk was disconnected while
the photo was open), Activity also shows a warning naming the photo, once
each time you open it. They are a little
soft at the edges at the camera's resolution, so the photo's own edges
guide them (the same refinement as the other masks). Like all masks they
are left out of Copy and Paste Adjustments and of presets; the two files of
a RAW+JPEG pair each have their own, and only the HEIC or JPEG has the
camera's data.

### Editing at 100%

At 100% and closer (`Z`, or **View ▸ Zoom to 100%**),
the loupe shows the photo's own pixels while you change a value, so you can
judge fine detail without letting go. A heavy edit updates less often but keeps
its detail. When you start a change, pan or zoom, part of the photo can look
soft for a moment. On raw files, White Balance and Noise Reduction
stay soft while the value moves, and the detail arrives once you hold still,
even with the control still held (a raw the app decodes itself, see [Raw files macOS can't decode](#raw-files-macos-cant-decode), keeps
its detail while White Balance moves). If that takes more than half a second, a
small spinner shows in the caption, and the same after you let go while the
photo's full detail arrives. The window keeps responding meanwhile, and moving
to another photo at 100% doesn't pause it. The histogram always describes the whole
photo, and at these zooms it can lag until you pause.

While a photo with a gain map is shown in HDR, the histogram describes its
whole HDR version, at the file's full brightness, the same on every display:
the left three fifths run from black to SDR white as before, a line marks SDR
white, and the right two fifths run up to 3 stops above it (anything brighter
collects at the right edge), with **HDR** in the corner. A picture fitted to the
display can differ from it. For a moment after the HDR version appears, the
histogram may show only its frame, with no curve, while it is counted; it never
shows the SDR version's counts under an HDR picture. The histogram behind the
Tone Curve stays the SDR version's, since the curve works on SDR tones.

A raw always opens with its decoder's own contrast and color rendering; the
Adjust tab has no choice of base rendering, and photos edited in an earlier
version with a flatter or more neutral base now open with the decoder's
default, their other edits unchanged.

### Raw files macOS can't decode

When the macOS raw decoder has no image for a
raw file (on macOS 27.2, the Fujifilm X-E3's lossless compressed files), the app decodes it with its own
decoder (LibRaw) instead of showing nothing. The app turns the sensor's
mosaic into a picture itself, on the graphics processor, for Fujifilm X-Trans
and ordinary (Bayer) sensors: a full-size X-E3 photo, at 100% or in an export,
is ready in well under a second (it took about eight). It also cleans up the
color speckles of high ISO photos and false color along fine edges, with a
fixed amount suited to each file's own noise; there is no control for it, and
**Luminance** under Noise Reduction works on top of it as before. Edges and
small colored details keep their color. Other sensors (and any file the
graphics processor can't handle) are decoded the slower way, as before.
Such a photo is shown with a
baseline look (brightness and contrast) built in, made to sit
close to, not identical with, a raw macOS decodes, so the two kinds start from
about the same place in one library. The look was matched on Fujifilm files;
a photo from another maker's camera can open up to half a stop darker than
macOS would show it. A Fujifilm photo shot with the camera's dynamic range at
200% or 400% is brightened by the stop or two the camera held back, as the
camera's own JPEG is; its brightest tones are then past white until Exposure or
Highlights brings them down. A Fujifilm file gets the camera's
own frame (6000 x 4000 for an X-E3) and the lens corrections the camera stored
in it, as the macOS decoder applies them to the raws it reads: distortion
(straight lines are straight), color fringing toward the corners, and corner
shading. There is no control for them; they line up with the camera's own JPEG
to within a pixel or two of the full-size photo, a little more in the far
corners. Blown highlights stay white right to the corners, at any white
balance. A file shot in a
camera's 1.25x crop mode, or one from an old Super CCD camera, is shown
uncorrected in the frame its decoder gives, as are files of other makers. You adjust it like any other raw, with
one difference: Noise Reduction has **Luminance** only. **Use machine learning** is dimmed
unless a paste or preset turned it on; it then says it isn't applied, and
Luminance applies instead. **White Balance** works as on any raw: the same
entries under **Mode** (**As Shot**, **Auto**, **Daylight** to **Flash**,
**Custom**), **Temperature** in Kelvin and **Tint**, so a white balance copied
from a raw macOS decodes, or a preset's, applies here too, and **Auto**
measures a Kelvin and tint. On any raw, choosing **Custom** keeps the
**Temperature** and **Tint** shown, so a paste carries those numbers. A photo
shot in light beyond the sliders' ends (under 2,000 K, say) shows the nearest
end; choosing **Custom** or moving a slider then changes the photo to that end's color, and **As Shot** brings back the camera's own. Two more things to know about the numbers. The Kelvin shown comes from the
app's own color data for the camera, which is not always what macOS reads for
the same camera (close for a Fujifilm X-E3 on the one file that could be
compared; about a fifth lower for an X-T3). So for the same camera and the
same light, a Kelvin value can read differently on a raw the app decodes
itself than on one macOS decodes, and one Kelvin can give a somewhat
different picture on the two kinds of raw. And a file that is not a DNG has color data for daylight only:
neutral tones come out neutral at any **Temperature**, but under very warm or
very cool light strong colors are a little less accurate than a raw macOS
decodes. If the app has no usable color data for a camera, the photo is shown
as shot and **Mode** says white balance is not available for it; a white
balance pasted onto such a photo is kept, marked as not applied, and **As
Shot** removes it. Temperature and Tint set on one of these photos by an
earlier build (before the Kelvin scale) no longer apply: **Mode** shows **As
Shot**, and you pick the white balance again. Tone, Presence, Tone Curve, Color Mixer, Color Grading, masks,
Lens, Effects, Sharpening and crop work as usual. Pasted adjustments or presets
from a raw macOS decodes keep their Color noise reduction, which
does nothing here. These
photos take longer to open, most of all at 100% or with a crop that needs the
whole frame (several seconds for a 24-megapixel Fujifilm file); once open,
changing White Balance does not decode them again. If a later macOS
decodes the camera, macOS decodes these photos from then on: they look
a little different, their white balance still applies, and thumbnails
made before keep the old look until the photo is edited or the cache is deleted.

### Black & White

**Black & White** (folded until you open it) turns the photo gray the way a colored filter on the lens does for black
and white film. Its check box is always shown: select it and the photo turns
gray by each color's brightness (every filter at 0); deselect it to compare with
the color photo, and your values are kept. Moving a slider or choosing a filter
also turns it on; a click that leaves a slider's value as it was does nothing.
There are five filters, **Yellow**, **Orange**, **Red**, **Green** and
**Blue**, each 0 to 100. A filter lightens colors like itself and darkens the
opposite ones: Yellow makes a blue sky slightly darker, Orange darker, Red much
darker (and lightens skin and reds, and darkens leaves); Green lightens leaves
and grass and darkens reds and skin; Blue lightens skies and haze and darkens
reds and skin. Filters combine, and a neutral gray keeps its level whatever they
say, so the photo's overall brightness stays about where it was. The row of five
names above the sliders sets one filter to 100, its full strength, and the
others to 0; it shows which filter is on only while the sliders are exactly
that. The same choices are in **Adjust ▸ Black & White ▸**: **Turn On / Turn
Off Black & White**, the five filters with a check mark on the one in effect,
and **No Filter** (every filter at 0, still gray). They act on the photo in the
loupe and have no keyboard shortcut (you can give them one in System Settings ▸
Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts). Undo and History name the
changes **Turn On Black & White**, **Turn Off Black & White**, **Black & White
Filter** (a slider, a filter, **No Filter**) and **Reset Black & White**; the
heading's reset turns it off with every filter at 0, as if it had never been
used.

The conversion comes after White Balance, the Light heading's tone sliders,
Tone Curve and the Color Mixer, so a Color Mixer luminance change still
lightens or darkens that color's gray (its hue and saturation then change
nothing). A Red, Green or Blue channel curve in Tone Curve also comes before
it, so it acts like one more filter rather than tinting the gray. Vibrance,
Saturation (which do nothing to gray) and Color Grading, which tints the gray,
come after it, and so do the masks, LUT, Vignette and Grain: a
mask's White Balance tints the gray where it applies (its Saturation and
Vibrance do nothing there), and Grain stays gray unless its Color is up. The
Color Fringes swatches keep showing their colors. Black & White is for the
whole photo: masks have no such control. It goes into Copy and Paste
Adjustments and presets like the other groups (a preset can carry it alone), a
copy made with Duplicate starts with the original's, and each file of a
RAW+JPEG pair has its own.
<!-- book: not-in-book -->
In `photocli develop`, setting a filter turns it on
unless the same command sets or resets `blackAndWhite.on`, and `blackAndWhite.on=true`
also turns a group that was turned off back on.
<!-- /book -->
A photo whose file already has
no color (a gray JPEG or TIFF) says the filters change nothing there; the
controls still work, for copying to other photos. Lightroom presets that make a
photo black and white still import as Saturation at -100 with Color Mixer
luminances (reported as approximated), not as this heading. Photos that don't
use it look exactly as before.

### Sharpening Map

Masking (Details ▸ Sharpening) holds sharpening back where
the photo is smooth, such as skies and skin, and keeps it on edges. To see where
it goes, turn on the **Sharpening Map** toggle under Masking, or choose
**Adjust ▸ Show Sharpening Map** (also in the loupe's context menu, which, like
the menu item, shows the inspector with Masking in view). The loupe then shows
the sharpening map in place of the photo, in the same frame and at any zoom:
white areas are sharpened, gray areas in part, and black areas not at all. A
**Sharpening Map** badge in the caption says so. The map follows Masking and
the other controls as you change them; once you pause, it is replaced by the map
of the full-size photo, which is what an export sharpens (a small spinner in the
caption shows while that takes more than half a second). After that, while you
change only Sharpening's controls, the map stays the full-size one, so it
doesn't change when you let go. Changing any other control shows a quicker
estimate again until you pause; the estimate shows smooth, noisy areas as less
sharpened than an export sharpens them. On a very large photo, or while your Mac
is busy, the estimate may show while you change Sharpening's controls too. With
Amount at 0 or Sharpening turned off, the map still shows where sharpening would
go; the badge reads **Sharpening Map · Not Applied** when nothing at all is
sharpened, and the text under the toggle says why. With Amount at 0, masks with Sharpness still
sharpen the areas they cover, with the Radius, Detail and Masking set here.
Turning Sharpening off turns the masks' Sharpness off too, so nothing is
sharpened; each mask keeps its Sharpness value, which applies again when you turn
Sharpening back on. Press Esc, click the toggle, or choose **Adjust ▸ Hide Sharpening Map** to see
the photo again. While the map is shown, hovering a preset or LUT
shows the map with it. The map is only a view: it is not saved, has no undo step, and never
reaches thumbnails, previews or exports. It ends when you move to another photo,
crop, paint, pick colors, add a mask, show the original or the mask overlay,
enter review or go back to the grid. Hiding it brings back the mask overlay if
it was on, and the original if it was on and no value changed meanwhile.

### Machine learning noise reduction

**Machine learning noise reduction** (raw files only): select **Use machine
learning** at the top of Details ▸ Noise Reduction to decode the photo with the
machine learning model in the macOS raw decoder, which reduces noise while
keeping edges. It runs on this Mac, and the app never downloads anything for
it. It is off unless you turn it on, photo by photo, and selecting or
deselecting it is one undo step. While it applies, **Luminance** sets its
amount and **Color** is dimmed: its value is kept and applies again when you
deselect **Use machine learning**. Rendering with it takes longer, often a
second or more: the photo you see stays on screen, a small spinner in the
caption shows after half a second, and you can keep moving between photos and
culling meanwhile. Copy Adjustments… with Noise Reduction checked, presets
that include Noise Reduction and Reset All carry it or clear it; pasting onto files that are not
raw leaves it off for them, and Activity says how many. It needs macOS 27 or
later and a camera the decoder supports. Elsewhere the check box is dimmed and
says why. A photo that asks for it where it cannot apply (on an older Mac, for
an unsupported camera, or when the decode fails) keeps the setting, renders
with Luminance and Color instead, and shows a **Machine Learning Not Applied**
badge in the caption, whose tooltip gives the reason. Exports say in Activity
how many photos were written without it, and why.

### Lens

**Lens** corrects what a lens does to a photo. It has four
groups, each with its own check box: **Distortion** and **Lens Vignetting**
first, then **Color Fringes** and **Color Alignment**. All are off until you use
them, and a photo you never touch renders exactly as before.

**Distortion** straightens lines a lens bends, and **Lens Vignetting** brightens
the corners a lens darkens (it is not the creative **Vignette** under Effects,
which comes last). Their check boxes are always shown: checking one turns it on, and so does
choosing a Source segment, moving its Amount or clicking Constrain to image while
it is off.
Each has a **Source**: **Auto** uses the correction table your camera stored in
the raw file; **Manual** shows one **Amount**, -100 to +100. For Distortion,
positive values straighten lines that bow outward (barrel), negative values lines
that bow inward (pincushion); +100 moves a corner by about 8% of the distance from
the center. For Lens Vignetting, positive values lighten the corners and negative
values darken them, up to 2 stops at the corner. Auto has no slider; to take the
camera's correction a little weaker, switch to Manual and set your own amount.
Manual keeps its own value, not the table's, and the amount stays with the photo
while Source is Auto (it applies only in Manual). The caption under Source names
what is in use ("Using the camera's correction table from this file", "Set by
hand") or why nothing happens: no table in the file; a table that could not be
read; a Mac that could not run the correction.

Many raws are already corrected when they are decoded: the system's raw decoder
corrects the lenses it knows (on the cameras tried, most Panasonic and Olympus
lenses, and some Fujifilm and Sony ones), and Fujifilm raws the app decodes itself
are corrected with the camera's own table. On those, Auto does nothing (its
segment is dimmed, its tooltip and the caption say why), so nothing is ever
corrected twice; Manual still works, and your amount is added on top of the
camera's correction. A file that is not a raw (a JPEG, the JPEG of a RAW+JPEG
pair, a HEIC) has no table, so Auto is dimmed there too. On these files, checking
the group (or clicking Constrain to image) starts it in Manual. Today Auto reads the tables of Fujifilm raws the
system decoder does not correct (for example the XF14mm and XF23mm f/1.4 on an
X-E3, whose tables correct vignetting) and the lens corrections stored in DNG
files; for other raws it says no table was found.

**Constrain to image** (under Distortion, on by default) scales the corrected
photo to fill its frame, with no empty edge, the way the camera frames its own
pictures: as little of the photo is lost as it can (correcting barrel
distortion it comes out slightly smaller, pincushion slightly larger). Off, the photo keeps the
lens's scale at its center and may show a black edge (correcting pincushion). Your
crop applies after the correction, and Distortion never moves red against green:
that is Color Alignment's job.

Distortion is applied first, before Color Fringes, Color Alignment, the spots,
masks and crop, so they all work on the corrected photo. Lens Vignetting lifts the
corners before Exposure and the tone sliders (except on a raw macOS decodes with
Exposure below 0: macOS lowers it while it decodes the raw, before its tone curve,
so highlights it had rolled off come back as they darken); a value it lifts past
white stops at white, so a clipped sky stays even toward the corners. Masks and spots are placed
in the corrected frame, so changing Distortion on a photo that has any asks first
whether to go ahead, since they can move away from what they cover: **Change**
(Return) makes the change as one undo step, **Cancel** (Esc) leaves everything as
it was, the slider included. A drag asks when you let go. It asks once per visit
to the photo (again after you add a mask or spot), once for a whole paste or
preset with how many of the photos have masks or spots, and never for Undo, Redo,
History or Reset All Adjustments. A paste counts only the masks and spots a photo
already has: spots that Copy Adjustments… brings are not asked about; they are
placed in the frame they had on the photo they were copied from, and a later
Distortion change asks as usual. To know whether to ask, a paste or preset on a
selection may first read the files of photos with masks or spots whose
Distortion is, or would be, on Auto; Activity then shows its progress under the command's
name, and **Stop** ends it without changing anything, as does any newer paste or
preset. It changes the photos that
were selected when you gave the command, even if you select others meanwhile. Lens Vignetting never asks. Undo and History
read **Turn On Distortion** and **Turn Off Distortion**, **Distortion Source**,
**Distortion Amount**, **Turn On Constrain to Image** and **Turn Off Constrain to
Image**, the Lens Vignetting forms (**Turn On Lens Vignetting**, **Turn Off Lens
Vignetting**, **Lens Vignetting Source**, **Lens Vignetting Amount**), and **Reset
Lens** for the heading's reset. Copy Adjustments… (with them checked; they
start unchecked) and presets carry both groups; each photo reads its own file's table for Auto, so a photo
without one is left as it was and says so in its caption. To correct a whole
shoot, save a preset of the two groups set to Auto and apply it to the selection.

### Color Fringes

**Color Fringes** turns a fringe's color gray where it lines a high-contrast
edge: purple or green halos along branches against the sky, window frames,
backlit hair, and the soft rims of out-of-focus highlights. It has two slots,
**Color 1** and **Color 2**, because purple and green fringes often appear
together. To fill a slot, click its eyedropper and click a colored fringe in
the photo: the pointer is a crosshair over the photo, and the **pixel magnifier**
beside it shows the photo's own pixels, with an outline around the one a click
takes and that pixel's R, G, B and L values (0–255, Display P3). At 100% and
closer that is the pixel under the pointer; zoomed out further, the most colorful
pixel under it. The slot then shows a swatch and the color's name. A drag still pans while
the eyedropper is on, and Esc cancels. A spot with almost no color is not taken;
the text under the slots says so and the eyedropper stays on. If the original
can't be read when you click the eyedropper, picking ends and the text under the
slots says so; make it available and click the eyedropper again. When the magnifier
reads **Almost no color**, a click there won't be taken. It shows the photo before
your edits (after lens correction while Distortion or Lens Vignetting applies,
and its plate says so), so its colors can differ from the photo around it and from the slot's
swatch. Change its zoom with the **Pixel magnifier** pop-up under the slots,
**View ▸ Pixel Magnifier**, the photo's context menu, or `-` and `=` while picking;
the app remembers it. Or, without
pointing at the photo, choose **Purple** or **Green** under **Common Fringe
Colors** in the slot's ⋯ menu (or the row's context menu); a slot filled this
way behaves exactly like one filled by picking. **Pick from Photo** in the same
menu arms the eyedropper, and **Clear** empties the slot. Each pick, choice or
clear is one undo step. Picking again for a filled slot hides that slot's
effect while you pick, so you can find the fringe again.

Under each filled slot, **Tolerance** widens or narrows the colors it grays:
colors at the middle of the range lose their color fully, colors toward its edge
less and less. A new color starts at a Tolerance that grays a typical fringe of
its kind; double-click the slider to go back to it. Graying keeps each pixel's
brightness, so edges gain no dark or light outline. Colors away from
high-contrast edges keep theirs, so a purple flower or a green leaf stays as it
is even when its color is in a range; only its outline can be grayed if it is a
high-contrast edge. The colors are matched on the photo as it comes from the
file, before the other adjustments, so changing Saturation, a LUT or
any later adjustment does not change what is grayed. (For a raw file, White
Balance is applied as the file is decoded, before that point, and so is
Exposure below 0 for the raws macOS decodes itself. After a large change to
White Balance, or to Exposure below 0 (lowering it, or raising it back up from
below 0), show the Fringe Map: if the fringe no longer shows white, pick or
choose its color again. Exposure at 0 or above does not matter.)

**Fringe Map** (the toggle under the slots, **Adjust ▸ Show Fringe Map**, or the
loupe's context menu) shows where fringe color is removed, in place of the
photo: white loses its color, gray in part, black keeps it. It works like the
sharpening map: a **Fringe Map** badge in the caption, the full-size map once you
pause, Esc to see the photo again. With Color Fringes turned off it still shows
the slots' reach and the badge reads **Fringe Map · Not Applied**. Clicking an
eyedropper while it is shown suspends it until the pick or Esc. Only one map is
on screen at a time; showing one replaces the other.

### Color Alignment

**Color Alignment** removes red/cyan and blue/yellow outlines that widen toward
the corners. Select **Align automatically**: the photo is measured (a small
spinner shows meanwhile), and the measured correction is saved with it, so every
rendering of the photo, in previews and exports, applies the same
correction.
<!-- book: not-in-book -->
`photocli` applies the same correction too.
<!-- /book -->
It is centered on the middle of the sensor, so cropping, rotating or
straightening never changes it. **Red/cyan** and **Blue/yellow** show the
correction; moving either sets it by hand from there and clears **Align
automatically**. Deselecting it removes the correction. Paste Adjustments and
presets measure each photo that receives automatic alignment for itself, with
progress in Activity; photos whose original is offline or can't be read are
left completely unchanged, and Activity says so. Hand-set values are copied as
they are. Lightroom presets that remove purple or green fringes, or remove
chromatic aberration automatically, import as Color Fringes (Purple, Green) and
Align automatically.

### LUTs

A LUT (look-up table, a `.cube` file) gives a photo a ready-made color look.
Under **Effects**, the **LUT** menu lists the LUTs by collection, starting
with the app's own **Built-in** collection (Warm, Cool, Fade, Mono, Sepia, Teal
and Orange, Cross Process and Bleach). In the loupe,
pointing at a LUT in the menu shows the photo with it, and choosing it applies
it; **None** takes it off. **Intensity** (0 to 100) sets how strongly it
applies, and **Color Space** is the color space the LUT was made for (most
creative LUTs expect sRGB). Once a LUT is applied, the check box at the end of
the **LUT** row turns it off to compare, and back on.

**Browse…** (or **Adjust ▸ Browse LUTs…**) opens the LUT browser, which shows
every LUT of one collection, or of **All Collections**, on the photo in the
loupe. Click a LUT and **Apply** (Return), or double-click it, to apply it; a
check mark shows the photo's LUT, **Remove from Photo** takes it off, and
**Cancel** (Esc) closes the browser. For a video the browser chooses its look
(see [Video looks](#video-looks)).

**Import…** in the browser (or **Adjust ▸ Import LUTs…**) reads a folder of
`.cube` files, or the files themselves. Its page sets where they go (**Add to**
a **New Collection**, with its **Name**, or an existing one), their **Color
space**, and each LUT's name, taken from the file's title or its file name
(click a name to change it); a file that isn't a readable LUT is listed but not
imported. **Import** copies the LUTs into the library, so moving or deleting
the files afterwards changes nothing. **Manage…** renames collections and LUTs,
changes a LUT's color space, adds LUTs to a collection (**Add LUTs…**), and
removes a LUT, or a whole collection after a confirmation. Photos that use a
removed LUT keep their look, and no file on disk is deleted. **Back** (Esc)
returns to the LUTs.

If the library's copy of a photo's LUT is gone, the photo is shown without it,
and a note under the **LUT** menu says so, naming the LUT. To get
the look back, import the LUT again (the same file gives the same LUT) or
choose another. Until then the photo's preview is made again each time it is
shown rather than kept, and exporting or publishing it fails with that reason.

Presets can carry a LUT, and a preset file exported from **Manage Presets…**
carries its LUTs with it.

### Presets

**Presets** (the Adjust tab's **Presets** heading, and **Adjust ▸ Apply Preset**)
apply saved adjustments to the photo in the loupe or to every selected photo
(videos take a preset's color and tone: see [Video looks](#video-looks)).
The heading lists the presets by collection, under the collections' own
headings (click one to open or close it; it stays as you left it). The
**Presets view** control at the right of the **Save…**, **Import…** and
**Manage…** buttons switches between **List**, the presets' names, and
**Thumbnails**, a picture of the focused photo with each preset. The list is
the default; if you saw thumbnails before, you see the list now, and one click
on the **Thumbnails** segment brings them back. The choice is kept for the
whole app and across launches. In either view, in the loupe, hovering a preset
shows the photo with it without changing anything, and moving the pointer off
shows the photo's own edits again; clicking it applies the preset (to the photo
on screen in the loupe, to every selected photo in the grid), as one undo step.
A check mark at the end of a row (an outline around a thumbnail) means the
photo already has that preset's settings. A row's tooltip gives the full name
and the groups the preset sets, and its context menu has **Apply** and
**Manage Presets…**. The list renders no pictures, so it also asks less of the
Mac while you edit. With Full Keyboard Access, Tab reaches the control and each
row; Space or Return applies the focused row. Hovering has no keyboard
equivalent. The **Save…**, **Import…** and **Manage…** buttons match the menu
commands in [Saving and importing presets](#saving-and-importing-presets) and [Managing presets](#managing-presets). **Copy Adjustments…**, **Paste Adjustments** and
**Reset All Adjustments** are in the ⋯ menu at the top of the Adjust tab, next
to **Original** (`\`) and, for a photo with a gain map, the **HDR** check box.

A newer version of the app may have given an adjustment a setting this version
doesn't have. This version shows the photo without that setting, and keeps it for
the newer version. You can edit the photo as usual. Resetting
an adjustment, or all of them, leaves such a setting on the photo; pasting adjustments
or applying a preset neither removes it nor copies it to another photo.

### Copy and paste adjustments

**Copy Adjustments…** (⇧⌘C; also in the Adjust menu, the context menus, the ⋯
menu and as a toolbar item) asks what to copy from the photo: the focused photo
in the grid, the photo on screen in the loupe, or the active photo while
comparing. Its sheet lists **Crop & Straighten** and the Adjust tab's headings
in the tab's starting order, whatever order you have given the tab, each group
with a check box; a heading's box checks or unchecks all its groups and shows a
dash when only some are checked. A group the
photo has changed starts checked, except **Crop & Straighten**, **Spots** and
the **Lens** groups, which start unchecked; a group it has not changed says
**No changes**, and **Resets on paste** once you check it, since pasting it
puts the other photos' group back to its defaults. A group the photo has
changed but turned off says **Turned off** and is pasted turned off; the Spots
row says how many spots there are. **Check All** and **Uncheck All** set every
box. **Copy** (Return) keeps what is checked and replaces any earlier copy;
VoiceOver says what was copied, and the toolbar's **Paste Adjustments** item
names it in its tooltip. With nothing checked Copy is dimmed. A photo with no
adjustments at all says so under the sheet's title, since checking a group then
only resets it on the photos you paste onto. **Cancel** (Esc) changes nothing. The
choices are not remembered: each Copy starts again from the photo. Masks are
never copied. **Paste Adjustments** (⇧⌘V) then changes only what was copied,
values and on/off, on every selected photo, as one undo step: a photo's other
groups, its crop (unless Crop & Straighten was copied), its masks and its own
spots (unless Spots was copied and the size matches) stay as they are. With
Full Keyboard Access, Tab reaches every box and Space checks it.

### Saving and importing presets

**Save Adjustments as Preset…** asks for a name, a collection and the groups of controls to include
(those the photo changes are checked): applying the preset replaces only those
and leaves the photo's other settings alone. A preset with all settings,
including one saved before Color Fringes and Color Alignment existed, also
replaces those two (clearing a photo's fringe colors and alignment), Black &
White (applying such a preset to a photo turned black and white turns it back to
color), and Distortion and Lens Vignetting (it turns them off, and asks first when
that moves the frame of a photo with masks or spots). **Manage Presets…** can take those groups out of it. **Import Presets…** reads this
app's preset files and Lightroom presets (`.lrtemplate`, `.xmp`, and
`.dng` mobile presets), or folders of them. A folder becomes a collection unless
its presets name their own, and a pack that holds a preset in several formats
gives one copy. Lightroom settings with no equivalent here (calibration,
masks, texture, crop, lens corrections, profiles and creative looks and the
like) are left out, and the import lists them. A standard profile (Adobe Color,
Adobe Standard and the like) is what the photo shows anyway, so it is not
listed.

**Import Presets…** also reads preset packs (`.lnpc` files), several at once
and alongside the other formats. Each pack becomes a collection named after
the pack (whatever folder it is in), with its presets in the pack's order and
named in the system's language when the pack has it, English otherwise; its
LUTs go in a LUT collection of the same name. A pack's
tools are carried over to this app's controls where they have one, some
approximately (Structure and Details Enhancer as Clarity, Supercontrast and
the Matte look as a tone curve, Warmth and Color Balance as color grading,
black and white through the Color Mixer, and the like); tools with no
equivalent here (Accent AI, Sky Enhancer, Atmosphere, Glow, masks and others)
are left out, and nothing is made up for them. A converted preset replaces
only the groups it sets. After an import with a pack, the preset manager
opens on its **Import Report**: per pack, each preset with what was mapped,
approximated or left out (click a preset to see the tools), tools the app has
no name for listed by the identifier the pack gives them under "Not
recognized", and the files that were not imported and why (not a preset pack,
damaged or incomplete, settings that can't be read, no presets, too large).
A LUT whose tool also changes contrast or saturation is listed as
mapped, and again as approximated for its contrast and saturation.
**Back** shows the presets, **Done** closes the sheet, and the manager's
**Import Report** button shows the last report again until the app quits.
Importing a pack again replaces its presets by name, keeping nothing changed
in **Manage Presets…** since (the report says "replaced"), and adds no
LUT twice. The pack is read in memory; nothing is extracted or
written outside the library. Packs are imported only from **Import**: the app
doesn't open them from the Finder.

### Managing presets

**Manage Presets…** opens a sheet that renames, moves,
exports and deletes presets and collections, and changes what each includes;
changes apply at once (deleting a preset or a collection asks first), and Done
closes it. An exported preset
file carries the LUTs its presets use, so it looks the same in
another library; double-clicking one of this app's preset files in the Finder
imports it.

A preset file can hold up to 1 GB uncompressed, most of it LUTs. A
larger export is refused, so export fewer presets at a time, and a file that
would be larger when opened is not imported. In an imported file, a value
outside its slider's range is set to the nearest end of the range.

### History

In the loupe, the **History** panel at the bottom of the inspector
(under the Info and Adjust tabs) lists the changes made to the open photo's
adjustments (or the open video's trim, look and sound), newest first, each with its name ("Exposure", "Crop", "Paste
Adjustments"…) and the time. It is collapsed until you open it: click its
heading, or choose **View ▸ Show History** (⌥⌘3, which also brings the
inspector back if it is hidden and puts the keyboard in the list). The entry
with the check mark and the heavier type is the photo's current state; it is
always the top one. Click an earlier entry, or choose it with the arrow keys
and press Return or Space, to put the photo in the state it had then. That is a
change like any other: it is saved, **Edit ▸ Undo** takes it back ("Undo Revert
to “Exposure”"), it adds a new entry at the top ("Revert to “Exposure”"), and
no earlier entry is removed. Undo and redo are listed too ("Undo Exposure",
"Redo Exposure"), so the list is a complete log of what happened to the photo.
Esc in the list returns the keyboard to the loupe. One entry is added per
saved change: a slider drag, a crop saved with **Done**, and a paste or preset
are one entry each (a paste adds one to every photo it changes, and none to a
photo that already had those values). Each photo, and each file of a RAW+JPEG
pair, has its own list. A list keeps the latest 100 entries, dropping the
oldest (fewer when the edits are very large, such as long brush work: the list
also has a size limit, and the newest entry is always kept), and cannot be
cleared. A copy (**File ▸ Duplicate**) starts with an empty list. History is kept in the library and is there
after you quit and open the app again, but it begins with the first recorded change:
there is no entry for the photo as it was before that change, so to get back to the start use **Reset All Adjustments**, **Undo** or the
**Original** toggle (which only shows the original); for a video, **Reset Trim**,
**Remove Look**, the Audio section's controls or **Undo**. While a crop is being edited, or a video's trim handles are
showing, the rows are dimmed and do nothing: finish cropping or trimming first. The panel
says so instead of listing when its original is
offline, when its adjustments were made by a newer version of the app and
cannot be read (they are never written over), or when the list could not be read.
An earlier state whose saved copy is damaged or from a newer version reports it
in Activity and leaves the photo unchanged. It is not shown in the grid or in
review mode. History is not written to sidecars or exports.
<!-- book: not-in-book -->
Edits made with
`photocli` are listed too, as "Develop (command line)" or "Mask (command line)".
<!-- /book -->

### Undo

⌘Z and ⇧⌘Z undo and redo culling, keyword, album and pair changes,
project and album renames, merges to HDR, duplicates, adjustments, crop and rotation, spots and masks, a
video's trim, look and sound, and the Info tab's descriptive fields (title,
description and the like), including changes made to many photos at once. Removing photos or a project from the library cannot be undone.

## HDR

### HDR

On a display with extended dynamic range, the loupe shows HDR photos
with highlights above white: floating-point DNGs (such as Lightroom's HDR
merges and the app's own DNG merges) and images with HLG or PQ encoding (such as
some cameras' HDR HEIF files). An **HDR** badge in the caption line under the
photo says so. The loupe first shows the cached preview, then the HDR render
from the original, so an HDR photo whose original is offline stays SDR. Their
HDR view turns off while one of these adjustments is in use, on the photo or in
a mask: Contrast, Whites, Blacks, Highlights above 0, Tone Curve, Color Mixer,
Color Grading, a LUT, Dehaze or Grain. This does not happen to
gain-map photos (see [HDR photos with a gain map](#hdr-photos-with-a-gain-map)). **View ▸ Hide HDR** turns HDR display off for every
photo, and **View ▸ Show HDR** back on; the choices described in [HDR photos with a gain map](#hdr-photos-with-a-gain-map) are kept.

### HDR photos with a gain map

Most iPhone HEIC and JPEG photos and Ultra HDR
JPEGs hold a gain map, information in the file that says how much brighter each
part of the picture is in its HDR version, mid-tones as well as highlights. Such
a photo opens in its SDR (standard range) version, as before. To see and edit
it in HDR, check **HDR** at the top of the Adjust tab, next to **Original**, or
choose **Adjust ▸ Turn On HDR** (**Turn Off HDR** to go back). The choice is
saved with the photo's edits: it is one undo step and a History entry
(**Turn On HDR**, **Turn Off HDR**), going back in History restores the setting
that entry had (entries from before you turned it on have it off), **Reset All
Adjustments** turns it off, and a copy made with **File ▸ Duplicate** starts
with its original's choice and keeps its own after that. Presets, **Copy
Adjustments** and **Paste Adjustments** never carry it or change it. Only HEIC
and JPEG files have the choice: raws, HLG and PQ files, TIFFs, PNGs and videos
don't. The check box and the menu item can't change it while the original is
offline, while comparing or while cropping; **Reset All Adjustments** chosen in
the grid still turns it off for a photo whose original is offline.

There is one set of adjustments: each edit changes the HDR version by as much,
in stops, as the SDR version, and every control of the Adjust tab works on the
picture's SDR tones (Highlights, curves and masks reach the same parts of the
picture in both versions). Light above SDR white has no control of its own, and
there is no control for how much HDR. Spots and Distortion move the HDR
brightening with the picture, so a healed light leaves no glow.

The badge in the caption line says which version is on screen: **HDR**, or
**SDR** for a photo with HDR off. Right after you open a photo with HDR on, the
cached SDR preview may show for a moment, with **SDR** and, after half a second,
a spinner, before the HDR version takes its place once.

When HDR is on but can't be shown, a warning sign and **SDR** say so, followed
by the reason. Where the caption line is too narrow for the reason, only the
warning sign and **SDR** remain, and the help tag and VoiceOver give the
reason. In the narrowest windows the stars, flag and label move toward the left
so that no badge covers them. If that isn't enough, the caption leaves things
out, starting with the position and the **Film Strip** button, and shows the
rating as one star and a number. **Copy** and **Filtered** can go too (the
window's title and subtitle still say both). The badge that says which version
is on screen and the **Offline** badge always stay. The reasons are:

- **SDR: HDR Hidden**: HDR is hidden; choose **View ▸ Show HDR** to see it.
- **SDR: No HDR Display**: the display has no extended range, or HDR is turned
  off for it in System Settings.
- **SDR: HDR Failed**: the HDR version couldn't be made; open the photo again to
  retry.
- The **Offline** badge beside **SDR**: the original is offline, so the cached
  SDR preview is shown. HDR returns when its volume is connected again.

While a sharpening or fringe map is shown there is no version badge, and the
photo returns in HDR when the map ends.

How much extra brightness a display allows depends on the display, its
settings and brightness, and whether the app is in front. Where a photo goes
brighter than the display allows now, the loupe fits the HDR version to the
display by the gain map's own rule, mid-tones included, and follows when you
change the screen's brightness or move the window to another display. The badge
still says **HDR**; its help tag gives how bright the file goes and what the
display allows now. Where a display allows little, the HDR version can look
close to SDR. The first HDR photo shown on a display may adjust its brightness
once more, a moment after it appears, while the app learns what the display
allows; later photos on that display open fitted to it. This normally happens
once per display each time the app runs, and can happen again if what the
display allows has changed since (its brightness, say).

Show Original shows the unedited HDR version; the mask overlay, Crop and Edit
Spots show the photo in HDR, with their handles and lines as before. The Pixel
Magnifier's plate and values stay SDR. Side-by-side comparison and review show
each photo as its choice says, each pane with its own badge and, while its HDR
version loads, its own spinner. Thumbnails, the
film strip and cached previews are always SDR, the same with
HDR on or off.
<!-- book: not-in-book -->
`photocli render` is always SDR too.
<!-- /book -->
To export a photo in HDR, turn on **Include HDR** when you export
(see [Export](#export)); otherwise exports are SDR. HDR editing needs macOS 26 or
later.

Camera raws stay SDR.

### Merging to HDR

**File ▸ Merge to HDR…** (⇧⌘L, and **Merge to HDR…** in
the grid's context menu) combines two to nine photos of one scene, taken at
different exposures (a bracketed series), into one new photo that holds the
light of the brightest and the darkest parts at once. Select the photos in the
grid and choose the command; a sheet lists them in the order they were taken,
with each one's shutter and exposure compensation, and one of them marked
**Reference**. Choose the format and press **Merge**; the sheet closes and the
merge runs in the toolbar's Activity item, with Stop (or **File ▸ Stop Merge**,
⌘.).

- **The reference** is the photo you click in the sheet's list (or choose with
  the up and down arrow keys there). It starts as the photo at 0 EV
  compensation, or the earliest when the files don't say which is at 0 EV, and
  the sheet forgets your choice every time it closes. The reference names the
  result, is the folder and project the result goes in, gives it its metadata,
  is what the other photos are lined up to and is where moving things are
  taken from. Any photo may be the reference, the darkest or brightest too;
  the Name and Folder lines follow your choice before you press Merge.
- **Auto-align** and **De-ghost** are checked every time the sheet opens. With
  Auto-align, hand-held photos are lined up to the reference (a small shift and
  turn); turned off, the photos are merged as they are, for a tripod series,
  and no photo is refused for not lining up. With De-ghost, anything that moved
  between the photos (a person walking, leaves) is taken from the reference
  alone, so it shows once; turned off, the photos are blended with no photo
  taking priority where things moved (a still scene with a flickering light).
  With both off the reference still names the result and gives it its folder
  and metadata.

- **TIFF** (16-bit, Display P3, tone-mapped) is a picture ready to view in any
  app. **DNG** (16-bit floating point, not tone-mapped) holds the merged light
  as it is: it opens as bright as the reference but flat, its highlights
  untoned, and you tone it in the Adjust tab, where the loupe shows its
  highlights on an HDR display. The choice is remembered.
- The result is a new file written next to the reference (in the reference's
  folder, when the photos are in several), named after it with
  `_HDR` (`IMG_1234_HDR.tif`), or `_HDR-2`, `_HDR-3`… when a file of that name,
  in any format, is already there (a DNG merged after a TIFF of the same photos
  is `IMG_1234_HDR-2.dng`, so the two never share a sidecar).
  It is the first file the app writes into a folder of originals; no original
  is ever changed or replaced. The photos are merged as they were shot: their
  adjustments in the library are not used.
- The new photo is an ordinary photo of the reference's project, with the
  reference's metadata (capture date, camera, lens, location), title,
  descriptions, keywords, rating, flag and color label, and gets a sidecar file
  when sidecars are written and it has values to hold. It is not added to the
  reference's albums, and nothing in the library links it to the photos it came
  from: search for `_HDR` to find merges. When the merge ends it becomes the
  selection in the grid, unless you have selected something else meanwhile;
  while the loupe, review or a comparison is showing, nothing moves (the
  selection and the photo on screen stay as they are). Activity says where the
  file is.
- Only photos merge, all raws or all non-raws (JPEG, HEIC, TIFF), never both;
  a RAW+JPEG pair counts once, as its raw. The sheet says why when a selection
  can't be merged, and Merge stays off: a video among the photos, more than
  nine photos, a photo together with its own copy (they are the same file),
  photos of different sizes, a photo over 150 megapixels (too large to merge),
  photos together too large to merge in this Mac's memory (a merge may use half
  of it, so the same selection may merge on a Mac with more; select fewer), an
  offline photo, a file that can't be read, or a reference whose folder the
  result can't be written to (a read-only disk); choosing a reference in a
  writable folder lifts that one. With Auto-align on, photos of another
  scene are found only while merging: the merge stops, nothing is added, and
  Activity names the photo that doesn't line up (merge photos of one scene, or
  turn off Auto-align). Photos with the same exposure
  settings get a note (merging them won't widen the range) but can be merged. A merged
  photo is an ordinary photo, so the app doesn't stop you selecting it with the
  photos it was made from; the result would count that light twice, so select
  only the original series.
- One merge runs at a time. Stopping it, or a failure, adds nothing and leaves
  no file. Quitting during a merge asks first, and Remove from Library is off
  until it ends.
- **Edit ▸ Undo Merge to HDR** takes the new photo out of the library and leaves
  its file on disk (Activity says where); Redo puts it back if the file hasn't
  changed. Merging again after Undo writes `_HDR-2`, since the first file is
  still there. To get rid of a merged file, remove it from the library and
  delete it in the Finder.

## Exporting and publishing

### Export

**Export** (**File ▸ Export…**, ⇧⌘E) writes the selected photos and videos,
or the one in the loupe, to a folder with their adjustments (a video with
its trim, look and sound). A
RAW+JPEG pair is exported once, from its RAW. The sheet's title says what it
exports (**Export 6 Photos**, **Export 2 Videos**, or **Export 8 Items** for
both, with "6 photos, 2 videos" under it). With videos only, the sheet shows
the folder, file names, the **Video** section and metadata, and no preset (export
presets are photo settings); with both, the photo sections are headed **Photo
File Type**, **Photo Size** and **Photo Watermark**, and the folder, file names
(one `{seq}` runs over everything) and metadata apply to both. A sheet on the
library window sets:

- **File names**: the original name, or a template with the import tokens, plus
  `{export:yyyy-MM-dd}` for today and `{seq:4}` for the position in the export.
  A copy (**File ▸ Duplicate**) is exported under its name in the library, with
  the original name and through `{name}`: `IMG_0412 copy.jpg`, so an original
  and its copies exported together get different names.
- **File type**: JPEG with a quality setting, or TIFF at 8 or 16 bits per
  channel with no compression, LZW or ZIP. Color space: sRGB (the default),
  Display P3, Adobe RGB (1998) or ProPhoto RGB.
- **Size**: full size, fit within a box, long edge, short edge or a percentage.
  Photos are never enlarged. Pixels per inch only change the print size. Resized
  exports can get output sharpening for screen or print.
- **Metadata**: all of it, all except location (GPS and place names), copyright
  and contact only, or none. Keywords, description, creator and copyright come from
  the library. Ratings and labels are never included. A MOV video keeps the
  capture date, camera make and model, software, location, title, description,
  keywords, creator and copyright. An MP4 video keeps the capture date (in its
  metadata), location, title, description, creator and copyright, but no
  keywords or camera make and model, and apps that read only the file's own
  header date it by the export instead; the sheet says so while **Format** is
  MP4 and **Include** is All metadata or All except location.
- **Watermark**: a PNG (transparent areas stay see-through), placed in one of
  nine positions with a margin, size and opacity, with a preview of the first photo
  while a watermark is on. Photos only.
- **Video**: **Format** MOV (the default, which keeps all of a video's
  metadata) or MP4; **Codec** H.264 (plays almost
  everywhere, the default) or H.265 (HEVC: smaller files that some older
  devices can't play); **Size** Original, 4K (2160p), 1080p (the default) or
  720p, where the number is the shorter side and videos are never enlarged (a
  vertical phone video at 1080p is 1080 × 1920); **Quality** High, Medium or
  Small. The last choices are remembered. A video is exported from its in point
  to its out point, to the frame, with its look (see [Video looks](#video-looks)),
  and with its sound in step and as set in its
  Audio section (see [Video sound](#video-sound)), keeping a phone
  video's varying frame rate and its rotation. Videos are always written in
  standard dynamic range (SDR), in 8-bit Rec. 709 color, and an HDR video (as
  an iPhone records by default) is converted to SDR on the way; the sheet says
  "This video is HDR. It is exported in standard dynamic range (SDR)." (or how
  many are) once it has read the files. HDR videos still play in HDR in the
  loupe.
- **HDR**: **Include HDR**, last under File Type, off at first (macOS 26 or
  later; earlier there is no check box and exports are SDR). With it on, each
  photo whose own **HDR** choice is on (a photo with a gain map, see [HDR photos with a gain map](#hdr-photos-with-a-gain-map)) is written as one JPEG holding the SDR picture and a gain
  map: it shows in HDR in viewers that support gain maps and as the ordinary SDR
  export everywhere else. The other photos are written as ordinary SDR files,
  and a RAW+JPEG pair, exported from its raw, is SDR. The HDR version is the
  photo's HDR version at its full brightness, whatever your display or **View ▸
  Hide HDR**; resizing and output sharpening apply to it as to the SDR picture,
  a watermark keeps its normal brightness, and the file states how bright the
  original goes, so a display that allows less fits it as the loupe fits the
  photo. For a photo whose file has only Apple's kind of gain map (iPhone
  photos from before iOS 18), a display that allows some but not all of the
  extra brightness can show the export up to about 0.07 stops (5%) brighter in
  mid-tones than the loupe; at SDR and at full brightness the two match.
  **Include HDR** needs JPEG and sRGB or Display P3: with TIFF, Adobe RGB or
  ProPhoto RGB it is dimmed, keeps its value, and says what to choose, and the
  export writes SDR files. Quality sets the SDR picture only, so a low quality
  makes HDR files smaller by less than SDR ones. The gain map is kept at every
  metadata level, **None** included. File names, pixels per inch and the
  existing-file choices are as for SDR files.
  The gain map is described the way macOS writes it on your Mac. On releases
  where macOS writes no ISO 21496-1 gain map (seen on macOS 26.7.2), the file
  describes it in XMP only, and apps outside Apple's may show such an export in
  SDR; this is untested. Either way the gain map carries nothing about the
  photo: if macOS ever writes anything else with it (information about the
  photo, say), the export doesn't pass that on, and the photo fails as an HDR
  photo that can't be written (below).
  An HDR file holds the same metadata as the SDR export, but Apple's apps and
  macOS may not show or report all of it, depending on the photo. What may be
  missing came from the original's IPTC fields: the place names (city,
  sub-location, state or province, country and its code), headline, credit,
  source, special instructions, category, supplemental categories, urgency,
  job identifier, caption writer, subject code and genre. So may the IPTC date
  and time created and digital creation date and time, which macOS otherwise
  works out from the capture date. Spotlight, for one, may find no city, state
  or province, country, headline, credit or instructions for the file, and may
  not list the caption writer among its authors. Those fields are still in the
  file (the worked-out dates never are, in either kind of file), so other apps
  may show them. The capture date is unaffected and reads as usual, as do
  keywords, title, caption, creator, copyright, usage terms and contact details.
  Only macOS's own image reading and Spotlight were checked.

A line under the sheet's title says what the export does with photos that have
HDR on: how many will be written in HDR and how many in SDR, or, with **Include
HDR** off, how many have HDR on and that the export is SDR (with what to choose
when the setting is on but the file type or color space rules it out). The
counts are the plan: a photo that then fails or is skipped is reported in
Activity.

A photo that can't be exported as edited is not exported: its LUT
is missing from the library (see [LUTs](#luts)), or this
Mac can't set up a lens correction, Color Alignment, Color Fringes or Spots
it uses. Nothing is written for it, Activity lists it with the reason and
what to do, and the rest of the export goes on. Publishing does the same.

Settings can be saved as **presets**. When files with the same names are
already in the folder, the sheet asks once whether to keep both (the new files
get numbered names), replace them or skip them. An export never replaces an
original in the library. When you export into a folder that holds originals (a
project's own folder, say) and some of the files in the way are originals, the
sheet says how many, and **Replace** writes those photos under numbered names
(`IMG_0412-2.jpg`) while replacing the other files as asked; exporting there
again adds `-3`, and so on. When all of them are originals, the sheet says so,
and the new files are written under numbered names. This covers every original in
the library, not only those of the photos you are exporting, and holds when the
folder is reached through a symbolic link, a name differs only in case, or the
original's volume is mounted at another place than last time. A file that is
byte for byte an original in the library is not replaced either, wherever it is
and whatever it is called: that is how an original is known on a disk the
library no longer recognizes, and it means an exact copy of an original (a
backup) is left alone too and counted with the originals. Checking the folder
can take a moment when it holds large files; pressing Export or Return again
meanwhile starts nothing more, and **Cancel** stops the check: nothing is
exported and the sheet does not ask. The export runs
in the background, with progress and Stop in the toolbar's Activity item; with
videos the bar moves within each video and says which one it is on ("video 2
of 3", or "item 2 of 5" with photos). One export runs at a time: Export is off
until it ends or is stopped. Stopping leaves no partly written file. When it
ends, Activity reports the result; there is no alert. If any photos could not
be exported (an offline volume, for instance), the report is a warning that
lists up to ten of them with the reason for each (for a video also: edits a
newer version of the app made, or a video that could not be converted); the
rest of the export goes on. The report says "videos" when only videos were
exported and "items" when photos and videos were. A photo that should be
written in HDR and can't be (its HDR version couldn't be made, macOS wrote its
gain map with something the export doesn't carry, or its original no longer has
a usable gain map) is never written in SDR instead: it is listed
as failed, no file is written for it (a file you chose to replace is left as it
was), and the report ends by saying that turning off **Include HDR** exports it
in SDR. Photos skipped because you
chose to skip existing files get a note of their own. The Finder can show the
files when it is done.

### Publishing to an Immich server

**Publishing to an Immich server** (**File ▸ Publish…**, ⌥⌘E; the toolbar's
**Publish**; **Publish…** in a photo's context menu) uploads the selected
photos, or the one in the loupe, to one of the Immich servers you added, with
their adjustments, and puts each on top of its original there. The same sheet
publishes to **Apple Photos** instead (see [Publishing to Apple Photos](#publishing-to-apple-photos)): **Destination** chooses which, for each run. Targets are
Export's: a RAW+JPEG pair is published once, from its RAW; each copy is its
own photo; videos are left out and counted; a photo whose original is offline
fails and the rest go on. Each photo is published as it is saved when you
press **Publish**. The sheet:

- **Destination**: **Apple Photos**, one of your servers, or **Add Server…**
  and **Edit “‹name›”…**, which open the server sheet in place of this one and
  bring it back after. The sheet opens on the destination you last published
  to; the first time, on your only server or the first by name, or on
  **Apple Photos** when no server is saved. The sheet's title names the
  destination: **Publish ‹n› Photos to “‹name›”** (a long name is shortened in
  the middle) or **Publish ‹n› Photos to Apple Photos**.
  Opening the sheet checks the chosen server, and choosing another checks that
  one; nothing else contacts a server. A server added for importing over
  `http://` is publishable too, with no second question, and the sheet always
  says **Not encrypted (http)** for it. If the chosen server's address or
  certificate is changed in the import window while the sheet is open, the
  sheet checks it again and keeps your choices. If that happens while
  **Publish** is checking the server, or while the question about photos
  already published is up, that Publish is given up: nothing is uploaded or changed on the server, the
  question closes, and under **Destination** the sheet says **This server's address
  or certificate changed. Nothing was published.** until you press **Publish**
  again (which uses the new address) or choose, add or save a server. A new name
  or key alone gives nothing up. If the chosen server is
  removed there, the sheet chooses no other destination, not even Apple
  Photos: **Destination** reads **None** with **This server was removed.**
  (also when it was your last server), its albums, folder map and checks are
  gone, and **Publish** and **Check Originals** are dimmed until you choose a
  destination or add a server; **Show in**, stacking, the file settings and
  the description stay. The same happens if you were editing that server from
  this sheet: **Save** saves nothing, and the publish sheet comes back as just
  described. If the library
  can't read what it saved for the server, the sheet says **The saved choices
  and folder map for “‹server›” couldn't be read. Check the choices below before
  you publish.** with **Try Again**. The choices it shows may then be those of a
  first publish, not the ones you used last. Until **Try Again** works, **Edit
  Folder Map…** is dimmed, and so are **Publish** and **Check Originals** while
  **Stack with original** is on; without stacking you can publish with the
  choices the sheet shows. If **Try Again** keeps failing, what was saved may be
  damaged: choose **Remove Server…** in the import window and add the server
  again, with its API key and folder map (see
  [Importing from an Immich server](#importing-from-an-immich-server)).
- **Album**: **None**, **New Album…** (a name; an album of that name may already
  exist, and the sheet says a second one will be made), or one of your albums.
  **Show in**: **Timeline** or **Archive**, set when the photo is uploaded. With
  Archive and stacking both on, a stacked original leaves the timeline with its
  edit, and so does the rest of its stack; their own visibility isn't changed.
- **Share Link**: **Create share link** (off every time the sheet opens) makes
  a link to what the run publishes; see [Share links](#share-links). With it on:
  what the link opens (with an album, the whole album, photos from earlier runs
  and from elsewhere included; without, only this run's photos), **Show
  metadata** (off at first; it includes location), **Allow download** (only
  with metadata shown, since Immich allows downloading only then),
  **Expires** (**Never**, or 1 hour, 1 day, 7 days or 30 days from when the
  link is made), and an optional **Password**, typed twice.
- **Stack with original** (on at first): see [Stacking on the original](#stacking-on-the-original). **Edit Folder Map…** and
  **Check Originals**.
- **Files**: the export presets and **Edit Settings…**, which shows Export's
  file names, file type, size, metadata and watermark settings on a page of its
  own (**Cancel** puts them back). The file uploaded is the one Export would
  write with the same settings, under the name the file name setting gives,
  and always SDR: the page has no **Include HDR**, and when a preset brings it
  on, a line under **Settings** says it applies to Export only. A server you
  have never published to starts from Export's settings with it off.
  **Description**: typed text replaces each file's description
  for this run only; left empty, each photo keeps its own; the library is not
  changed, and at a metadata level without descriptions it isn't sent.

What the server is told: the file, its name, its capture date and whether it
goes to the timeline or the archive. Ratings, flags and labels are never sent,
and no location apart from what the metadata level leaves in the file. Immich
dates each photo at its capture date at every metadata level: when the file
carries no date (at **Copyright and contact only** and **None**), the app sends
the time of day the photo was taken as if it were UTC, so Immich shows the
time you took it; among photos from other time zones it may sort off by the
offset. A photo with no capture date at all is dated by its original file's
modification time.

The key needs **asset.upload** and **asset.read** to publish at all (a key with
only these two can be saved from **File ▸ Publish…**; from the import window a
server needs import's permissions). An album also needs **album.read** and
**albumAsset.create**, and a new album **album.create**. Stacking needs
**user.read** and **stack.create**. A share link needs **sharedLink.create**.
A missing permission is named under the option that needs it, and **Publish** stays dimmed until you add it in Immich
and choose **Check Again**, or turn the option off.

The sheet asks for **user.read** only when **Stack with original** is on, but
the app also uses it to tell your photos on the server from a partner's.
Without it, a photo whose upload was interrupted may be held back, and the
results say the app couldn't tell whether the server already has it. To send
it, add **user.read** to the key in Immich, then choose **Retry Failed** or
publish the photo again.

The run goes in the background, in Activity, with **Stop** (and **File ▸ Stop
Publishing**, ⌘.). Each photo is filed in its album and stacked right after its
own upload, so stopping leaves only the photos in progress without their album
or stack. The server stopping to respond (after three more tries), a rejected
key, a changed certificate or a missing permission stops the run. When a run
ends while a file is being uploaded, a file not yet fully sent is abandoned at
once; for one fully sent the app waits up to 10 seconds for the answer and
records the photo if it was accepted. Until the run has ended, Activity says
**Stopping…** (**Stopping. Waiting for “‹name›” to answer…** while an answer
is awaited), **Stop** is dimmed, and no other publish can start.

If publishing ends just after a file has been sent, because you stop or quit,
the server is lost or the app crashes, the server may have a photo the app hasn't recorded. It isn't marked In Library
yet. When you next publish it, the app first looks for that file on the server.
If it is there, the app records it, reports it as already on the server and
sends nothing. The server's copy stays as it was first sent: a title, caption,
keywords, **Metadata** or **Show in** choice you changed in between doesn't
reach it. Take care with location: a copy first sent with **All metadata** keeps
any location it had, even if you have since chosen a **Metadata** setting that
leaves location out, and a share link made by this publish includes that copy,
so with **Show metadata** on, visitors can see the location. The results list
such photos under **Already There, Left as Sent**, and name both **Metadata**
choices when that is all that changed. To replace a copy, delete it in Immich,
then publish the photo again and choose **New Copy**; without deleting it, New
Copy adds a second photo and the first stays. Immich may keep a deleted photo,
location included, in its trash until the trash is emptied.
If you edited the picture or changed the file settings in between, or an update
of the app draws it differently, it is sent as a new photo, without the Skip or New Copy
question. While the server can't say whether it has the file, the photo isn't
sent and the results say the app couldn't tell. A photo can still end up on the
server twice if you changed its date or moved it to the locked folder in Immich,
or publish it again while the server is still taking in the first upload.
Quitting while publishing asks first.

When a run ends, Activity says what happened (published, already on the server,
skipped, stacked, not stacked, videos left out, failed, not finished, not
published because publishing stopped), with **Show Results…**, which stays on the message for as long as the message is in
Activity; **File ▸ Publish Results…**, which does not depend on Activity, opens the
results of the run that ended last (a retry's ending counts), and
the **Run** pop-up earlier ones, latest first. Only a run that made a share
link also opens **Publish Results** on the library window by itself when it ends,
so **Copy Link** is in front of you (see [Share links](#share-links)); every other ending, and
a Retry Failed, only posts to Activity. The results list every failed, unfinished and unstacked photo
with its reason. **Retry Failed** repeats only what did not succeed, with the
run's server, settings and choices: it uploads no photo twice, makes no second album or stack, and finishes
the album and stacking of photos already uploaded. It first checks the server,
as part of the run (Activity says **Checking “‹name›”…**, with **Stop**); if the
check fails, the run reports what it found and sends nothing. Pressing **Stop**
while it is still checking calls the retry off and changes nothing: nothing is
sent, no new message appears, and the run keeps its results, its time and what
the next **Retry Failed** covers (its **Show Results…** is dimmed only while the
retry runs). After a stop caused by the server, it also publishes the photos not
reached; after your own Stop it doesn't, and stopping a retry once it has started
on its photos counts as your own Stop. It is offered until you quit, and not
while another publish runs, after the server was removed, or after its address
changed (the results say which, and stay open). It is not offered when a later
publish to that server has already sent every photo it would cover: the results
say **A later publish already sent the photos left to retry.** in its place, and
the run's counts and lists stay as that run recorded them. Unfinished steps are not kept after you quit. Stack the photo in
Immich, or publish it again as a New Copy. That stacks the existing photo if
the server finds the file identical; otherwise the first upload stays loose
beside the new one. The rendered files are temporary and are removed when the
run ends; originals and sidecars are never written. The standalone importer
can't publish.
<!-- book: not-in-book -->
`photocli` can't publish either.
<!-- /book -->

### Stacking on the original

For each photo the app looks for its original on
the server: the photo it was imported from; for a copy that has no link of its
own, the photo its original was imported from, so a copy stacks where its
original does; otherwise the photo its RAW+JPEG partner was imported from.
Only that one is tried. If the server doesn't return it, or it can't be used,
the app looks through the **folder map** for a photo of an Immich external
library at the path the server sees. The folder map is a list of pairs: a folder on this Mac and the
path the server reads it as (`/mnt/media/photos`, say). When folders overlap,
the longest one wins; a folder on a disk is still found when the disk mounts
at another place. A slash typed at the end of a server path is dropped when you
press **Done**. Under each pair, the first selected photo in that folder
shows where it will be looked for. Capital letters count; an accented name is
found whichever way it is encoded. Only your own photos count as originals,
never a partner's at the same path, and never one in the trash, hidden or
locked, a video, one this library published, or (through the folder map) one
of a different size; two that qualify are "more than one match" and neither is
used. **Check Originals** says, before anything is uploaded, how many photos
have an original and why the others don't. A photo without an original is
still published, unstacked, with the reason in the results.

The published photo becomes the top photo of its original's stack. If the
original is already in a stack, every photo of that stack ends in one stack
with the new photo on top, earlier publications included; several edits of one
original in a run all join it, the last in the grid's order on top. When a
published photo joins a stack, any photo of that stack that is in the server's
trash drops out of it, and if you restore it, it stays unstacked; the one
exception is the stack's former top photo, which returns to the stack (not on
top) when restored, unless a later publication has replaced that stack while
it was still in the trash, which drops it too. The app makes no request to
find photos in the trash and reports nothing about them. If the server refuses the stack (a locked top photo, say),
the photo is still published and the stack is left as it was; that counts as a
failure that **Retry Failed** finishes.

### Publishing again to an Immich server

When photos were already published to that server (even
before the server was removed and added again at the same address), the app
asks once: **Skip** (the default) leaves them alone, **New Copy** publishes
them again as new photos, and **Cancel** sends nothing. Nothing on the server
is ever replaced. When the server already has an identical file, byte for
byte, it reports the photo as already on the server; it gets the album and the
stack unless it is in the trash, hidden, or the server won't show it, which the
results say. An unchanged photo published again doesn't always make an
identical file: with a caption or a capture time, the metadata in the file can
come out in another order after the app was quit and opened again, and New Copy
then adds a second copy. Photos published from this
library show as **In Library** in the import window.

### Share links

With **Create share link** on, the run ends by making one
Immich share link, once its uploads and filing are done and if at least one
photo finished; Activity says **Making the share link…** meanwhile. With an
album it is a link to the album, so it shows every photo in that album, later
additions included; without one, it is a link to the photos of this run that
are on the server, those it uploaded and any the server already had (photos
you chose to skip are not in it). Anyone who has the link can open it, without
an account. Links made earlier stay as they are: each run makes a new one, and
the app never reads, changes or removes a link; to turn one off or delete it,
use Immich. Visitors can't upload. The link's address uses the server's
external domain when one is set in Immich, otherwise the address you saved;
when that is a local-network or `http://` address, the results say the link
works only on that network, and when the external domain is a plain `http://`
address they say **It isn't encrypted: its address starts with http://.**
When a run makes a link, **Publish Results** opens on the library window by
itself, with the **Share Link** section first; **Copy Link** copies the link,
and **Done** (or Esc) closes the sheet. If another sheet or alert is up when
the run ends (Export, the preset manager, a file panel, a confirmation or alert) or the
⌘K keywords popover is open, the results wait and open once it has closed,
without touching what you typed in it. The sheet doesn't bring the app to
the front or take the keyboard from another app: if the app is in the
background or hidden (⌘H), or the window is minimized or not in front, the
results are on the window when you bring it forward. With no library window open nothing
opens. Every run that makes a link opens it, and a link you make later from
**Create Link…** is shown in the sheet you are already looking at. Nothing is
copied to the pasteboard and no notification is sent. Activity also says
whether a link was made, with **Show Results…**, and **Copy Link** in the
results (or **File ▸ Copy Share Link**, for the run that ended last) copies it,
also after you have closed the sheet; **File ▸ Publish Results…** opens it
again. The results show only where the link points, never the address itself. The app keeps
the link until you quit, and never stores it or the password: write the
password down, since it can't be shown again.

When no link is made the results say why, and offer **Create Link…** for
the photos that finished, with the same choices and the password typed again;
it is offered only for a run that had **Create share link** on. That is the
case when you stop the run or the server stops it, and when the server
answers the request without making a link (the results say **No share link
was made.** with the server's reason, such as a key without
**sharedLink.create**). With an album, if photos reached the server but none
could be added to the album, the results say **No share link was made: no
photo was added to the album.**; **Retry Failed** adds them, and **Create
Link…** is offered once one is in the album. If the server's answer to making
the link is lost, or a gateway in front of it answers with a temporary error
(such as 502 or 504), the link may have been made, so the app doesn't try
again (that could leave a second public link): check your links in Immich,
and **Create Another Link…** if you still want one. On the **Create Share
Link** page, a request that made nothing leaves what you typed, the password
included, so **Create Link** tries again with it; a lost answer returns to
the results. While a link is being made, the page's **Cancel** reads
**Close**: closing it doesn't stop the request, the results show **Making the
share link…** in place of **Create Link…**, **Retry Failed** waits (**A share
link is being made.**), and the link appears in the results when the server
answers. Once a **Retry Failed** has published or filed photos and **Create
Link…** is offered, the results show only that button where they had said publishing was stopped, no
photo was published or no photo was added to the album, and Activity drops
that line; a link that may have been made, or a refusal with the server's
reason, is still shown. After **Retry Failed**, an album link already shows the photos it
filed; a link to photos doesn't change, and **Create Link for ‹n› More
Photos…** makes another for them. Show metadata and Allow download are
remembered for the server; the rest is chosen each time.

### Publishing to Apple Photos

Choose **Apple Photos** under **Destination**
in the publish sheet to add the selected photos to your System Photo Library
(the library the Photos app uses for iCloud Photos) as new photos, with their
adjustments. Each is the file Export would write with the same settings, under
its name; a RAW+JPEG pair goes once, from its RAW, each copy is its own photo,
and videos are left out and counted, as for a server. The app asks macOS for
permission to *add* photos only: it never sees, changes or deletes anything
already in Photos, and creates no album. macOS asks for that permission the
first time you press **Publish** with Apple Photos chosen, not before; the
sheet says so until it has been answered. Every publish adds new photos:
nothing in Photos is ever replaced.

With Apple Photos chosen the sheet shows only **Destination** and **Files**:
albums, **Show in**, share links and stacking are Immich's, and their choices
stay as they were for your server. The **Files** section works as for a
server, the presets, **Edit Settings…** and **Description** included, and its
caption says what each file carries at the chosen metadata level. Ratings,
flags and labels are never sent, and the app sets no title, caption, keywords
or location on the photo: only what the file carries reaches Photos, and
Photos decides which of a file's tags it shows. At **Copyright and contact
only** and **None** the file has no capture date, so the app sets the photo's
date in Photos to the capture date as it is added: the exact moment when the
photo recorded its time zone offset, and otherwise the capture's clock time
taken as UTC, which Photos may show shifted by your Mac's time zone (a photo
with no capture date gets none). At the other levels Photos reads the date
from the file. If
iCloud Photos is on, published photos are uploaded to iCloud with everything
in the file, as the sheet says. The file settings and preset you used last for
Apple Photos, and that Apple Photos was the destination, are remembered for
the next publish; the description is not.

If adding to Photos is turned off for the app, the sheet says **Adding to
Photos is turned off**, dims **Publish** and sends nothing: turn it on in
System Settings ▸ Privacy & Security ▸ Photos (**Open System Settings…** goes
there), then come back to the app, or choose **Check Again** (which says
**Still turned off.** if nothing has changed yet). If it is
restricted on this Mac (by Screen Time or a management profile, say), the
sheet says **Photos access is restricted on this Mac** (**Still
restricted.** after a **Check Again** that finds no change): the app can't
change that. After the app is rebuilt or replaced, macOS can keep an answer that no
longer matches it, so publishing reads as turned off even though the setting
is on. **Still off after you turned it on?** under the message shows the line
that clears it for this copy of the app, `tccutil reset Photos ‹bundle id›`
with the bundle identifier of the copy you are running; **Copy Command**
copies it. Paste it into Terminal, then choose **Check Again**, and the next
**Publish** asks again.

### Publishing again to Apple Photos

When photos were published to Apple
Photos before, the app asks once: **Skip** (the default) leaves them out, **New
Copy** adds them again as new photos, and **Cancel** sends nothing. Every photo
the app has published to Apple Photos is asked about, whether or not you have
edited it or changed the file settings since, as for a server; New Copy adds
the photo as it is now. The question rests only on the app's own record of
what it published, since the app can't look in your Photos library: a photo
you deleted in Photos is still counted as published before, and New Copy puts
it back. Access to Photos is read again when you answer: if it was turned off
in the meantime, nothing is published and the sheet says so. Publishing to
Apple Photos and to a server are separate: neither asks about the other's
photos. A switched or restored System Photo Library is not noticed either.

The run goes in the background, in Activity, as **Publish to Apple Photos**
(**Adding ‹n› of ‹total›**), with **Stop**, **File ▸ Stop Publishing** and the
quit question; one publish runs at a time, to any destination. Each photo is
recorded as soon as Photos accepts it, before the next is handed over. Photos
can't cancel a photo it has started adding, so **Stop** waits for it (Activity
says **Stopping. Waiting for Photos to finish adding…**) for at most 10
seconds; a photo Photos accepts in that time is recorded and counted. If
Photos answers later than that, or the app crashes just after handing a photo
over, the photo may be in Photos with no record: a
later publish doesn't ask about it and simply adds a second copy. Access turned off or
restricted during a run, or the Photos library becoming unavailable or
switched, stops the run; the results say which, and how to turn access on
again. Not enough space, a file Photos can't use, or a photo Photos couldn't
add (after two more tries when it was interrupted) fails only that photo, with
the reason. **Retry Failed** repeats only the photos that weren't added, with
the run's settings and no question; it first checks access to Photos
(**Checking access to Photos…**), so after turning access back on it needs
nothing else. The rendered files are temporary and are removed when the run
ends. The standalone importer can't publish to Apple Photos, and
a scripted or test launch of the app never reaches your Photos library.
<!-- book: not-in-book -->
`photocli` can't publish to Apple Photos either.
<!-- /book -->

## About and data

### About

The first item of the app menu, **About** followed by the app's
name, opens the About window; **Help ▸ About** followed by the app's name is
the same item and opens the same window (there is only ever one). It shows the app's version and build,
then a thank-you to the projects the app relies on: LibRaw, darktable,
LightCraft, GRDB and ExifTool, each with a sentence on what it gave, its
license, and a link to its page. A link opens in your browser; the About
window contacts nothing, and it works without a network. (The app contacts a
network only to reach an Immich server you added, and only that server.) Below the list are
the app's own copyright and its license (the GNU General Public License,
version 3 or later). **View License**, beside LibRaw, LightCraft and GRDB and
under the app's own license statement, opens that text in a window of its
own, where it can be selected, copied and searched (⌘F, then ⌘G and ⇧⌘G);
several can be open at once. The button is there only when this copy of the
app carries the text: a copy built before the license files are packaged into
it shows the license names and links only. 
<!-- book: not-in-book -->
The version line is left out when
the app runs without a bundle (`swift run`).
<!-- /book -->
Esc or ⌘W closes the About
window; it can be made taller, not wider. The standalone importer has the
same window under its own name.

### Data locations

- Catalog: `~/Library/Application Support/<app folder>/Library/catalog.sqlite`
- Previews: `~/Library/Caches/<bundle id>/Previews/` (safe to delete; regenerated on demand)
- Backup copies of the catalog: `~/Library/Application Support/<app folder>/Library/Backups/`

After an update that changes how photos are drawn, every preview and
thumbnail in the library is made again once, as you browse: the grid and the
loupe fill in as they do after an import. The version that draws raws macOS
can't decode with the app's own demosaic (see [Raw files macOS can't decode](#raw-files-macos-cant-decode)) is one such update. Your edits
are not touched.

Only one copy of the app opens a library at a time. When another copy of the
app or a command-line tool is using the library, the app waits a moment, then
says so (with the other one's process ID) and quits without opening it: quit
the other one or wait for it to finish, then open the app again. It also says
so and quits, changing nothing, when it can't mark the library as in use (for
example because its folder is read-only), and when a newer version of the app
has updated the library: update the app, then open the library again.

#### Backup copies

The app keeps copies of the library's catalog, the one file that holds your
projects, albums, ratings, keywords, edits, copies, history, masks, presets
and publish records.

- **When:** before an update of the app changes the catalog, and when you open
  the app and the newest copy is more than a week old. The weekly copy is made
  in the background while you work. An app left running for weeks makes none
  until you open it again.
- **Where:** in `Backups`, in the library folder beside the catalog. Each name
  has the date and time and says why the copy was made, such as
  `catalog-2026-12-21-143005-weekly.sqlite` or
  `catalog-2026-12-21-143005-before-update.sqlite`.
- **How many:** the newest 5, of both kinds together. Older ones are deleted
  once a new one is complete, except one you locked in the Finder: it stays
  until you unlock it. Other files in `Backups` are left alone.
- **Room:** up to five times the catalog's size.

Each copy is checked when it is made: one that doesn't pass isn't kept.

#### What the copies don't cover

- Your photos and videos, their sidecars, LUT files, previews (the
  app makes them again), settings and server keys.
- The loss of the disk: the copies are on the same one as the library. Keep a
  Time Machine or other backup of your Mac as well.

#### When the library is damaged

- **When an update has to change the catalog,** the app checks it first. If it
  is damaged, the app says so, changes nothing and quits. It also quits,
  changing nothing, when it can't make the backup copy first: free some space
  or make the folder writable, then open the app again.
- **When the weekly copy is due,** the app checks the catalog too. If it is
  damaged, the library stays open and the app warns you, each time you open it
  until the check passes. Restore a copy soon: what you do meanwhile may be
  lost.
- **When a weekly copy can't be made,** a warning in Activity says why. The app
  tries again the next time you open it.
- **When there is no copy to restore,** restore the whole library folder from
  another backup. If you have none, moving the catalog's files away (step 3
  under Restoring a copy in the Finder) starts an empty library. You can add
  your photos to it again, with the ratings and keywords in their sidecars but
  without their edits.

#### What a restore loses

- **The library goes back to the day of the copy.** Edits, imports and albums
  made since are gone from it. The photo files stay where they are, and you can
  add them again.
- Sidecars written since are newer than the library, and may show under
  **Changed on Disk**.
- Photos published since are no longer known as published. Publishing them
  again can make duplicates.

#### Restoring a copy in the Finder

- **Step 1.** Quit the app, and don't open it again before step 6: without a
  catalog it would start an empty library.
- **Step 2.** In the Finder choose **Go ▸ Go to Folder…** (⇧⌘G) and enter
  `~/Library/Application Support/‹app name›/Library`. (The Finder doesn't show
  the Library folder in your home folder otherwise.)
- **Step 3.** Make a new folder there, such as "Old catalog". Move
  `catalog.sqlite` into it, **and `catalog.sqlite-wal` and `catalog.sqlite-shm`
  if they are there**. They belong to the old catalog: left behind, they can
  damage the restored one. Leave everything else where it is.
- **Step 4.** Open `Backups` and select the copy you want. Choose **Edit ▸
  Copy**, go back to the library folder and choose **Edit ▸ Paste**. Don't drag
  it: that takes the copy out of `Backups`.
- **Step 5.** Rename the pasted file to exactly `catalog.sqlite`. If you had
  locked the copy in the Finder, first select the pasted file, choose **File ▸
  Get Info** and turn off **Locked**: the app has to write to it.
- **Step 6.** Open the app. To go back to an earlier version of the app,
  install that version first: the newer one would update the catalog again.
- **Step 7.** Check your library. The app never deletes "Old catalog": delete
  it when you no longer need it. To undo the restore, quit the app, move the
  catalog's files into another new folder as in step 3, then copy **all** the
  files in "Old catalog" back to the library folder and open the app.

<!-- book: not-in-book -->
A catalog that a `photocli` restore replaced is a folder in `Backups`: in step
4, paste all the files in it, and leave out step 5.

#### Restoring a copy with `photocli`

Quit the app, list the copies, then restore one by its name:

```bash
swift run photocli backup list
swift run photocli backup restore catalog-2026-12-21-143005-weekly.sqlite
```

It checks the copy first, and keeps the catalog it replaces in `Backups`, where
the app never deletes it. See [Scripting](#scripting).
<!-- /book -->

<!-- /book -->

<!-- book: not-in-book -->
## Development options

Every launch option takes exactly one value (AppKit treats a stray argument as a
document to open, which keeps the main window from appearing).

| option | effect |
|---|---|
| `--library-root <folder>` | use a self-contained catalog and cache in `<folder>` |
| `--benchmark-scroll <report.json>` | run the grid scroll benchmark, write the report, quit |
| `--debug-script "<commands>"` | drive the UI and take window snapshots (see `DebugScript.swift`); not in release builds (below) |
| `--demosaic libraw` | decode raws macOS can't decode with LibRaw's own demosaic, as before the app's (for comparing; `RAW_DEMOSAIC=libraw` in the environment does the same for `photocli` and the tests, and `photocli render --demosaic libraw` for one render) |

A test launch must name its library with `--library-root`: a copy of the app
with a bundle identifier other than the release one (such as
`<release id>.debugtest`), a launch with `--debug-script` or
`--benchmark-scroll`, and `swift run` (which has no bundle identifier).
Without it the app writes the reason to standard error and quits with status
64, before it opens or creates anything in the data locations above. Unless
the launch has `--debug-script` or `--benchmark-scroll`, it first shows an
alert that says so; a scripted launch ends at once, without one. The
bundle identifier only separates preferences, so without this a test copy
would open your library.

A launch that can't open its library (see [Data locations](#data-locations))
writes the reason to standard error and quits, changing nothing:

| status | the library |
|---|---|
| 75 | is in use |
| 73 | can't be locked |
| 65 | was updated by a newer version |
| 66 | has a damaged catalog |
| 74 | has to be updated, and a backup copy of its catalog couldn't be made first |

A scripted launch (`--debug-script`, `--benchmark-scroll`) shows no alert
first. When the weekly check finds the catalog damaged, or the weekly copy
can't be made, a scripted launch goes on: it writes a line to standard error
and the warning to Activity, shows no alert, and its status is the script's
own. `--benchmark-scroll` runs neither the check nor the copy, so that they
aren't in its figures.

The debug script is in the bundle you build yourself, not in the released
apps. A release build (`RELEASE_BUNDLE=1 Scripts/build-app.sh all`, which the
release workflow runs) leaves out the script's commands, the fake Immich
server and the fake Photos library, and a copy of either app started with
`--debug-script` writes to standard error that this build has no debug script
and quits with status 64, without opening a library or showing a window.
`Scripts/package-release.sh` packages release builds only.

A debug script can check what it drives. `await <condition> [<seconds>]`
waits until the condition holds (the grid lists the library, the grid or
loupe has the keyboard, the window's catalog writes have finished, the loupe shows the photo, the editor's render is done, an
import, export or publish has finished, a file is there), 30 seconds at most;
`expect <query> … <value>` compares a value (the item count, a photo's
rating, flag or label, the selection, an adjustment, Undo's name, files in a
folder) with the one given. A check that fails, or a command the app doesn't
know, ends the run at once with a line on standard error and status 1 (an
`expect`), 2 (an `await` that timed out) or 64 (a command that can't run). A
script whose checks pass quits with status 0 at `quit`, as before.
`Scripts/test-app.sh` runs a set of such scripts against the bundle on scratch
libraries, and the pre-push hook runs it.

`Scripts/build-app.sh` signs the bundle ad hoc. With `SIGNING_IDENTITY` set
to a code-signing identity in your keychain (its name, part of it, or its
SHA-1, as `security find-identity -v -p codesigning` lists them) it signs with
that identity instead, so macOS keeps the app's Photos permission across
rebuilds; an identity that isn't there fails the build.

`photobench` generates synthetic libraries and profiles import, preview
generation, cache reads and catalog queries. See
[PROFILING.md](PROFILING.md) for results and commands.

## Scripting

`photocli` (built with `swift build --product photocli`) works on a library
from the terminal: `render` a file or a version to PNG, JPEG or TIFF with
adjustments, `query projects` and `query images` (smart-album rules as JSON),
`develop` (set and reset adjustments; `--dry-run` only shows the result;
`--set hdr.on=true` or `false` sets a gain-map photo's HDR choice, refused for a
file without a gain map or an original it can't read),
`rate`, `flag`, `label`, `export` (with `--settings '{"hdr": true}'`, or a
preset with **Include HDR** on, photos whose HDR choice is on are written with a
gain map as Export writes them; the output's `hdr` object gives how many files
were (`written`, `files`) and, when the file type, color space or macOS rules
HDR out, `sdrReason` and a `message` saying what to choose), `merge` (an HDR merge of `--version`s, as
**File ▸ Merge to HDR…** makes it, `--format tiff` or `dng`, `--reference` a
version of the series, `--no-align` and `--no-deghost` to turn those off;
prints the written file's `path`, the `reference` and whether it aligned and
de-ghosted (`align`, `deghost`); it writes no sidecar; stopped with Control-C it can leave a
hidden `.…partial` file beside the reference, which you can delete), and `mask list`, `mask add`, `mask set` and
`mask remove` (a version's local adjustments; `--dry-run` only shows the
result). `mask add --shape subject`, `people` or `background` finds the mask
in the original on this Mac and stores the result in the library; with
`--dry-run` it looks and reports what it found (`detection`: state, instances,
size) and stores nothing. A detection that fails is still added, with no
result, and `detection` says why. `mask list` gives each such component's
`state` (`found`, `empty`, `failed` or `missing`) and `instances`.
`mask add --shape cameraPortrait`, `cameraSkin`, `cameraHair`, `cameraTeeth`
or `cameraGlasses` uses the data the camera recorded in the original (see
Masks from the camera) and stores only the kind; on a photo without that
data it changes nothing and says which kinds the photo has. `mask list`
gives each camera component's `state` (`found`, `empty`, `absent` or
`unreadable`), read from the original.
`render` and `export` draw a version's spots; spots are made and
changed in the app only. `noiseReduction.machineLearning=true` turns on machine learning noise
reduction; `render` and `export` report in their JSON whether it was applied,
and why not. `export --policy overwrite` replaces existing files but never an
original in the library: such a photo is written under a numbered name and
counted in the result's `protectedMasters`. `render --out` never writes over
the file being rendered. When `render` reads a library (`--version`, or
`--library-root` named), it also refuses any of that library's originals and
any file with the same contents as one. It stops with the code
`outputIsMaster` and writes nothing. A file rendered without `--library-root`
reads no library at all, not even the standard one, so there only the file
being rendered is refused: name the library to have its originals protected.
A version that can't be rendered as edited, because its LUT isn't
in the library read (a file rendered without `--library-root` reads none) or
this Mac can't set up one of its steps (a lens correction, Color
Alignment, Color Fringes or Spots), is not rendered: `render`
stops with the code `notRenderedAsEdited` and writes nothing, and `export`
lists it under `failures` (`missingLookTable` or `kernelUnavailable`) and
exports the others. `colorFringes.color1=purple` (or `green`, or OkLab `L,a,b`) fills a
fringe slot, `colorFringes.tolerance1=40` sets its Tolerance, and
`colorAlignment.automatic=true` measures the original and stores the
correction (`colorAlignment.red` and `blue` set it by hand), and
`colorAlignment.automatic=false` alone removes it, as unchecking does. `photocli adjustments` lists every adjustment and its range;
`photocli help` lists the commands. Each prints one JSON object. Pass
`--library-root` as for the app; without it the standard library is used
(except by `render` of a file, which then reads no library).

It can read a library at any time, but it changes one only while the app has
it closed: while the app is open, `develop`, `rate`, `flag`, `label`, `merge`,
`mask add`, `mask set` and `mask remove` refuse and say so. Reading (`query`,
`mask list`, `render`, `export`, and `--dry-run`) opens the catalog
read-only: it never updates a library made by an earlier version, and stops
with the code `incompatibleCatalog` on one this `photocli` is too old or too
new for (open it in the app first, or use the matching `photocli`). The
commands that change a library update one made by an earlier version, as the
app does, and refuse one a newer version updated, with the same code. Changes made from
the terminal cannot be undone in the app, but `develop`, `mask add`, `mask set`
and `mask remove` add an entry to the photo's History, which can be reverted to there.

Before one of those commands updates a library made by an earlier version, it
checks the catalog and makes a backup copy, as the app does. It stops with the
code `damagedCatalog` when the catalog is damaged, or `backupFailed` when the
copy can't be made, and changes nothing. `photocli` makes no weekly copies.

`backup list` lists the copies, newest first, and works while the app is open
and when the catalog is damaged or missing. It gives the `folder` and, for each
of the `backups`, its `name`, `date`, `size` in bytes, `kind` (`weekly`,
`before-update`, or `replaced` for a catalog that a restore replaced), `schema`
(`current`, `older`, `newer`, or `unreadable`) and `usable`: whether this
`photocli` can restore a copy of that `schema`; damage is found only when it is
restored.

`backup restore <name>` puts a copy in the catalog's place, and works when the
catalog is damaged or missing. It checks the copy first, and keeps the replaced
catalog, with its latest changes, in `Backups`; `replaced` in its answer says
where. A copy made by an earlier version is restored as it is, so that version
can open it. What a restore loses is under [Data locations](#data-locations).
When it stops with one of these codes, the library is as it was:

| code | reason |
|---|---|
| `libraryLocked` | the app or another command is using the library |
| `backupNotFound` | there is no copy of that name |
| `damagedBackup` | the copy is damaged |
| `incompatibleBackup` | the copy was made by a newer version |
| `writeFailed` | the disk is full, or the library folder can't be written |
<!-- /book -->
