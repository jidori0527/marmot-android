import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // As the Windows runner opens it, 1280 by 720, where every page's tabs
    // fit; less on a screen that has less.
    var size = NSSize(width: 1280, height: 720)
    if let screen = NSScreen.main?.visibleFrame.size {
      size = NSSize(width: min(size.width, screen.width), height: min(size.height, screen.height - 28))
    }
    self.setContentSize(size)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
