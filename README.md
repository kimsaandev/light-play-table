# Light Play Table

[한국어](README.ko.md)

**Turn a round table into a playground of light for toddlers.** A small projector shines nine games onto the table, and a webcam lets children play with their bare hands. Made with Godot 4 for children aged 1 to 3.

![Six games on a round table: dolphins and sea friends, a stream, balloons, light painting, hide-and-seek and musical instruments. Two simulated hands move across them.](docs/light-play-table-demo.gif)

*These are the real games, recorded at a fixed frame rate. The hands are simulated, so you see the projector image without a table or child. On-screen text is in Korean.*

## Try it with a mouse

You need [Godot 4.7 or newer](https://godotengine.org/download/) and a computer that can run its Forward+ renderer.

```sh
git clone https://github.com/kimsaandev/light-play-table.git
cd light-play-table
godot --path .
```

On Windows you can double-click `Start.cmd` instead. Click or drag on the circle to play, and press 1 to 9 to change games.

## Set it up on a table

You need a projector pointing down at the table, a webcam that sees the whole table, and a light-coloured surface. A phone works too, with an app that turns it into a webcam.

### 1. Fit the picture to the table

1. Put small stickers at the exact centre of the table and at 12, 3, 6 and 9 o'clock on the rim.
2. Run `Start.cmd`. Press F2 to move to the projector and F11 for fullscreen.
3. Press F1 and drag the five crosshairs onto the stickers.
4. Press F1 again to save.

The centre sticker matters. Many perspective warps keep the rim perfectly round while shifting everything inside it, and the fifth point removes that error.

### 2. Teach the camera where the table is

Install Python 3.12, keep the game open and run `HandTracking.cmd`. The first run sets up its own Python environment and downloads the hand model.

Four coloured dots appear on the table. In the camera window, click them in order: red, green, blue, purple. Press Enter when the cyan circle matches the table edge.

On macOS or Linux, install `vision/requirements.txt` and run `python vision/hand_touch.py`. These systems have not been tested.

## The games

| Key | Game | What hands do |
| --- | --- | --- |
| 1 | Sea friends | Dolphins follow a hand and somersault. Rays, an octopus, a crab and a pufferfish react to touch |
| 2 | Stream | Water parts around hands and ripples off the rocks. Drag a rock to change the current |
| 3 | Balloons | Fingertips pop them, whole hands push them away |
| 4 | Shapes | Drag each piece to its matching place |
| 5 | Animals | Touch a card to hear the animal |
| 6 | Garden | Tap for a flower, drag for a trail. Butterflies fly away from hands |
| 7 | Light paint | Fingers draw glowing lines that fade after seven seconds |
| 8 | Peekaboo | Brush the leaves aside to find three animals |
| 9 | Instruments | Eight instruments around the rim. The xylophone and piano play *Twinkle, Twinkle, Little Star* note by note |

Pictures face the nearest edge, so they look upright from any seat. After three minutes, the next game starts once nobody has touched the table for 12 seconds.

## Controls

| Key | Action |
| --- | --- |
| F1 or M | Open or save the table mapping |
| F2 | Move to the next monitor |
| F11 | Fullscreen |
| 1 to 9 | Choose a game |
| A | Automatic game changes on or off |
| Shift + Esc | Quit |

In the camera window, C recalibrates, N changes camera and Q quits. If touches land in front of or behind a fingertip, adjust them with `[` and `]`.

## How it works

- [main.gd](scripts/main.gd) draws every game to a square image and warps it onto the table. [calib.gd](scripts/calib.gd) solves the perspective transform from the five points.
- [hand_touch.py](vision/hand_touch.py) finds hands with MediaPipe and sends table coordinates to the game over local UDP. Camera images stay on your PC.
- [vision_input.gd](scripts/vision_input.gd) turns those coordinates into touches.
- [activity_stream.gd](scripts/activity_stream.gd) runs a wave simulation on the GPU, with rocks and hands as obstacles.
- [art2d.gd](scripts/ocean/art2d.gd) draws the sea friends in code, and [sfx.gd](scripts/sfx.gd) synthesises everything except the recorded animal calls.

To add a game, extend [activity.gd](scripts/activity.gd) and list it in `ACTIVITIES` and `NAMES` in `main.gd`.

### Use another sensor

Send JSON to UDP `127.0.0.1:4242` on every frame. The table centre is `0, 0` and its radius is 500.

```json
{"t": [[1, 120.5, -40.2]], "h": [[60, 0, 140, 0, 140, 90, 60, 90]]}
```

`t` lists fingertips as `[id, x, y]`. A new id is a press, and a missing id is a release. The optional `h` lists hand outlines as flat lists of coordinates.

## Development

| Command | Use |
| --- | --- |
| `.\HandTracking.cmd --demo` | Send two simulated fingertips, no camera needed |
| `.\HandTracking.cmd --pick` | Choose a camera |
| `.\HandTracking.cmd --point palm` | Follow the palm for children who pat with a flat hand |
| `.\DepthSensor.cmd --sim` | Run the depth receiver against a simulated phone |

### Experimental iPhone depth sensor

[ios](ios/) contains an app that streams depth from an iPhone or iPad Pro with LiDAR, and [depth_touch.py](vision/depth_touch.py) turns it into touches. Depth can tell a touch from a hovering hand, which a webcam cannot. The receiver has only been tried with the simulator, and the app has not run on a real device.

## Good to know

- A webcam cannot tell whether a hand touches the table or hovers above it. The games respond to hands over the table for that reason.
- Point the projector straight down and keep children from looking into it.
- There are no automated tests.

## Licence

The code is under the [MIT License](LICENSE). The animal recordings in `sounds` are **not**: they keep their own licences, mostly CC BY-SA 3.0, listed in [CREDITS.txt](sounds/CREDITS.txt). See also the [third-party notices](THIRD_PARTY_NOTICES.md).
