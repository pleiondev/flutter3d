# AR on the phone's own viewer

The quickest way to put a product in somebody's room is to hand it to the
AR viewer their phone already has. On an iPhone or an iPad that is Apple's
Quick Look, which reads USDZ. On Android it is Google's Scene Viewer, which
reads GLB. Each one puts the model on the floor with its own lighting and
gestures. The engine only decides which file goes to which viewer and at
what address.

## Step 1: Say where the files are

`ViewerAr` holds a USDZ for Quick Look and a GLB for Scene Viewer. Both
have to be at addresses the phone can fetch, since the viewer downloads
the file itself. `title` is what Scene Viewer shows above the model, and
`fallback` is where an Android browser without Scene Viewer goes instead.

{{code ar}}

Leave `usdz` out and an iPhone gets no AR button. Leave `glb` out and
Scene Viewer uses the viewer's own source if it is an `https:` address.

## Step 2: Give an app a way to open it

In a browser `ViewerAr` opens AR by itself. In an app it needs `launch`, a
function that opens an address, because this package carries no platform
code for starting another app. url_launcher's `launchUrl` is enough. This
page keeps what it is handed instead, so you can read it.

{{code launch}}

## Step 3: What each platform gets

`addressFor` answers the address for a platform, in a browser or not, and
`routeFor` names the viewer. An iPhone gets the USDZ as it is. An Android
app gets Scene Viewer's `https:` address. An Android browser gets an
`intent:` address with the fallback page inside it. A desktop gets nothing.

{{code route}}

Pick each place under **Opened on** and read the address in the corner.
Switch on **Press the AR button** and the launcher is handed a
`ViewerArLaunch` with the address, the route and the title.

## Step 4: The product

The scene is a lamp on a turntable. AR takes the file, not this scene, so
what you see here is what the page draws while the phone's viewer is
closed.

{{code product}}

{{code check}}

> **Tip.** On a product page all of this is one argument:
> `ModelViewer3D(source: 'https://example.com/lamp.glb', ar: ViewerAr(usdz: ...))`
> shows the AR button where the platform has a viewer, and its
> `arButtonBuilder` gets a `ViewerArButton` naming the route, so the
> button can say "View in your room" or show the right icon.
