// Pat A Cake - nạp lớp CSS "kiểu Elementary" chồng lên theme đang dùng.
// Nạp lại mỗi khi đổi theme (ví dụ bật/tắt Chế độ tối), nên không phụ thuộc theme nào đang được chọn.
const St = imports.gi.St;
const Gio = imports.gi.Gio;
const Mainloop = imports.mainloop;

let extensionPath = null;
let sheet = null;
let themeSettings = null;
let handlerId = 0;
let timeoutId = 0;

function loadSheet() {
    try {
        let theme = St.ThemeContext.get_for_stage(global.stage).get_theme();
        theme.unload_stylesheet(sheet);   // tránh nạp đôi
        theme.load_stylesheet(sheet);
    } catch (e) {
        global.logError("patacake-elementary: " + e);
    }
}

function init(meta) {
    extensionPath = meta.path;
}

function enable() {
    sheet = Gio.File.new_for_path(extensionPath + "/patacake.css");
    loadSheet();
    themeSettings = new Gio.Settings({ schema_id: "org.cinnamon.theme" });
    handlerId = themeSettings.connect("changed::name", function () {
        if (timeoutId) Mainloop.source_remove(timeoutId);
        // Chờ Cinnamon đổi xong theme rồi mới nạp lại lớp CSS của mình.
        timeoutId = Mainloop.timeout_add(800, function () {
            timeoutId = 0;
            loadSheet();
            return false;
        });
    });
}

function disable() {
    if (timeoutId) { Mainloop.source_remove(timeoutId); timeoutId = 0; }
    if (themeSettings && handlerId) { themeSettings.disconnect(handlerId); handlerId = 0; }
    themeSettings = null;
    try {
        let theme = St.ThemeContext.get_for_stage(global.stage).get_theme();
        theme.unload_stylesheet(sheet);
    } catch (e) {
        global.logError("patacake-elementary: " + e);
    }
}
