// Widget tests cannot initialize the native bridge (RustLib.init loads the
// cdylib), so the UI is covered by integration tests on a device instead.
void main() {}
