# Virtual displays

Use a virtual display as a separate desktop for screen sharing or recording. Windows you move there leave your physical screen.

## Create a display

1. Open **Settings → Virtual Displays** and choose **Add Display**.
2. Select its tile, name it and choose a size. For a custom size, enter **Width and Height** within the range shown. **High Resolution** doubles the rendering dimensions, which must also fit that range.
3. Choose **Apply and Recreate** for a running display or **Create Display** for a stopped one. Position it in [Arrangement](arrangement.md).

## Status and changes

Select a tile to check whether the display is running and which size it reached. Editing a field leaves the desktop active until you choose **Apply and Recreate**. Windows may move while it restarts.

## Come Back at Launch

Enable **Come Back at Launch** to recreate this desktop when Candela opens. Hold Shift during launch to skip automatic creation for one session. You can still create the display manually.

## Remove a display

Choose **Remove Display…** and confirm **Remove**. Windows move to your other displays and the slot’s settings reset. A stopped display still occupies a slot until removed.

## Limits

Virtual displays have no hardware brightness or DDC controls. They rely on a [private macOS interface](../../README.md#a-note-on-private-apis) that may change with macOS updates.

macOS keeps a colour profile for each display identity. Candela reuses one identity per slot, even after removal.
