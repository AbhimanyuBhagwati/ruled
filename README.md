# Ruled

An old-school notebook for the iPad and the Apple Pencil: cream paper, blue lines, a red margin line, and a pencil that
behaves like one. It opens on the page where you stopped, ready to write.

<p>
  <img src="docs/page.jpg" width="32%" alt="A cream page with notes, a shaded moon and a yellow highlight">
  <img src="docs/night.jpg" width="32%" alt="The same page on night paper">
  <img src="docs/notebooks.jpg" width="32%" alt="The notebooks, with the menu of a cover">
</p>

Pictures from the iPad simulator. The words and the moon are a made-up sample, drawn by the app's own pencil engine.

Last changed 2026-12-28. Every figure here comes from the code or from a measurement. What has not been tried is under
"Not tested".

## Using it

| To | do this |
| --- | --- |
| write | use the Pencil. A finger or the hand never leaves a mark |
| write darker or lighter | press more or less |
| shade | tilt the Pencil until its side touches (below about 42°) |
| change the tool | tap a pencil at the edge. Or double-tap the Pencil itself: eraser and back, as set in the iPad's Settings |
| get a finer or broader lead | tap the yellow pencil again when it is already in use |
| rub out | take the eraser. A light touch takes out a letter, a firm one a word |
| undo, redo | the arrows, or a tap with two fingers, or with three |
| turn the page | swipe with one finger. Behind the last page there is always a new one |
| come closer | two fingers apart |
| change paper and lines | the round button at the top right: Cream, Yellow, Green, Night; Wide, College, None |
| see all pages | the four squares |
| go to the other notebooks | the books at the top left. A long press on a cover: write its label, another colour, share, throw away |

The Pencil writes everywhere, also where the tools are: they move aside. Only a tap picks one up. They can be dragged up
and down with a finger, and "Pencils on the right" moves them for writing with the left hand.

## Keeping it on the iPad

With a free Apple account Apple lets the app open for seven days. **Ruled for iPad** in the Applications folder of your
home folder puts it on again with one click, for seven new days. It works by cable or over the same Wi-Fi. The notes stay on the
iPad, and each time they are also copied to `~/Ruled notes` on this Mac, with a PDF of every notebook to read.

Developer Mode has to stay on (Settings, Privacy & Security). **Deleting the app from the iPad deletes the notes with
it.** Copies can be put back with `Tools/ipad.sh putback FOLDER`.

Never use `devicectl device copy to` with `--remove-existing-content true` on the app: it empties the whole storage of the
app, whatever folder is named.

## The pencil

- **Paper has a grain and the lead catches on it.** The page does not store grey dots but how much graphite, blue, red and
  yellow lies where. The grain is applied when the page is shown, so it is sharp at every size, a light line is broken up
  by it, and going over a line twice makes it darker.
- **It follows pressure and tilt.** Tuned to a real page: the hand it was made for presses with about 23 % of what the
  Pencil can feel and holds it at 51°.
- **It is quick.** The line is drawn as far as the tip will be when the picture is seen. While the Pencil writes, the
  picture asks Metal for the very next refresh of the screen instead of the one after it, and the app watches whether it
  gets there in time (`Ruled/Page/Pacer.swift`). Measured on the iPad: 24 ms from the tip to the screen on the ordinary
  way, without one late picture in 800. The short way is not measured yet.
- **Old pages keep their look.** Each line remembers which make of the lead it was drawn with (`Lead.newest`). Whoever
  changes a lead raises that number and keeps the old values for the old lines.

Real measures, at the 132 points an iPad has to the inch: lines 11/32 inch apart (wide) or 9/32 inch (college), the red
line an inch from the edge.

## The notes

In the Files app under On My iPad, Ruled. Nothing is sent anywhere; the app has no network code.

    Notebooks/<notebook>/notebook.json    cover, paper, lines, and the pages in their order
    Notebooks/<notebook>/<page>.ink       the lines on one page; a page without any has no file
    Notebooks/<notebook>/label.ink        what is written on the label
    Removed/                              what was thrown away in the last 30 days

A page is saved in the first pause of 0.4 seconds, at most 3 seconds after a line, and at once when the app is left. A file
that cannot be read is put aside and never written over; if the list of pages is lost, it is put together again from the
pages; lines the disk refuses are kept and tried again.

**An `.ink` file:** the letters `RULED`, a byte 1, the length of what follows once unpacked (4 bytes), then the data packed
with LZFSE. All numbers are little-endian. Unpacked: the number of lines (4 bytes), and for each line

| | |
| --- | --- |
| id | 16 bytes |
| tool | 1 byte: 0 graphite, 1 blue, 2 red, 3 yellow, 4 eraser |
| lead | 1 byte: 0 fine, 1 medium, 2 broad |
| make of the lead | 2 bytes |
| seed for the crumbling | 4 bytes |
| number of points n | 4 bytes |
| x, then y | n × 4 bytes each, floating point, in points of the page |
| pressure | n × 2 bytes, 65535 is the most the Pencil can feel |
| angle to the paper | n × 2 bytes, 65535 is upright |
| direction it leans | n × 2 bytes, 65535 is once round |
| seconds since the line began | n × 4 bytes, floating point |

## Working on it

Needs Xcode 26 or newer. The shaders are compiled when the app starts, so the Metal Toolchain is not needed.

| | |
| --- | --- |
| `Tools/ipad.sh` | builds it, puts it on the iPad and starts it (`renew`, `copy`, `putback`: see the top of the file) |
| `Tools/simulator.sh -finger YES` | runs it in the simulator, where a finger plays the Pencil |
| `Tools/check.sh` | 29 checks in a few seconds that no line gets lost: 400 files cut short, 3,000 spoiled ones, a lost list, a disk that refuses |
| `Tools/test.sh` | uses the app like a person, on iPadOS 27.3 and 26.0.1 at the same time; pictures in `build/test` |
| `Tools/demo.sh SIMULATOR` | puts scribbled notebooks into the app on a simulator: 120 pages, a very full page, damaged files |
| `Tools/memory.sh SIMULATOR` | does everything five times over and reads the memory after each round |
| `Tools/make-mac-app.sh` | makes Ruled for iPad.app again, for example when this folder has moved |

`Ruled/Engine` draws and knows nothing of the screen (it also runs on the Mac), `Ruled/Notebook` keeps the files,
`Ruled/Page` is the page with its tools, `Ruled/Shelf` the notebooks and the overview.

`Ruled/Page/Gauge.swift` writes down times, touches and what the Pencil says, in the app's `Library/Caches/measure.txt`, at
most 8 MB. It is for tuning and never leaves the iPad by itself.

## Tested

- 15 flows on simulated iPads with iPadOS 27.3 and 26.0.1: writing, undoing, leaving right after a line, turning pages by
  hand and in landscape, all papers and lines, notebooks, throwing away and putting back, sharing, 120 pages, a page with 991
  lines, damaged notebooks. Four sizes of window. The accessibility audit of Xcode, and the largest letters.
- 29 checks that no line gets lost.
- Memory in five rounds: level (app 103 MB, pictures 271 MB, with a 120-page notebook). The check finds a leak made on purpose.
- On the iPad itself (iPad Pro 12.9-inch, 5th generation, iPadOS 27.2.1): writing on a real page, the ordinary way to the
  screen, start in 0.3 seconds, copying the notes, putting them back byte for byte, renewing with one click.

## Not tested

- On the iPad: the short way to the screen, the double tap on the Pencil, how well the palm is told from a thumb.
- A disk that is really full (a folder that refuses to be written was tried), months of use, battery.
- An iPad with a 60 Hz screen, or with an Apple Pencil Pro.
