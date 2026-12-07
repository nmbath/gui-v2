guiv2examples.CardExample - Type 5 (QuickAccessPaneCard) Plugin
===============================================================

gui-v2 loads this example only in a Debug build, or when it runs a UI
test, because its app ID, guiv2examples, is only for examples. See
../README.md.

Injects a compact dashboard card into the Controls pane (the overlay
opened by the controls icon in the status bar). The card shows battery,
solar, and water status in a compact row layout, plus a water pump
switch.

Card types:
  cardType 1 = Controls pane (appears alongside ESS, EVCS, inverter cards)
  cardType 2 = Switches pane (appears alongside switch group cards)

This example uses cardType 1 (Controls).


1) Build the plugin

  cd examples/guiv2examples.CardExample/
  python3 ../../tools/gui-v2-plugin-compiler.py \
    --app-id guiv2examples \
    --name CardExample \
    --card CardExample_BatteryCard.qml 1

This produces guiv2examples.CardExample.json.

2) Deploy to device

  scp guiv2examples.CardExample.json root@venus.local:/tmp/
  ssh root@venus.local
  mkdir -p /data/apps/available/guiv2examples.CardExample/gui-v2/
  cp /tmp/guiv2examples.CardExample.json /data/apps/available/guiv2examples.CardExample/gui-v2/
  ln -sf /data/apps/available/guiv2examples.CardExample /data/apps/enabled/guiv2examples.CardExample
  svc -t /service/start-gui

3) Verify

Tap the controls icon (top-left of the status bar) to open the Controls
pane. The Plugin dashboard card appears after the built-in control cards,
showing battery, solar, water, and the water pump switch.
