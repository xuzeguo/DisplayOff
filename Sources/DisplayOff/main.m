// DisplayOff — macOS 菜单栏一键息屏工具（Objective-C / AppKit）
// 左键点击菜单栏图标：立即关闭所有显示器背光（pmset displaysleepnow）
// 移动鼠标或按键盘：macOS 原生唤醒显示
// 右键（或 Control+点击）：菜单（立即息屏 / 开机自启 / 关于 / 退出）
// 系统保持运行，不进入睡眠。
// 用 clang 直接编译，规避部分 Command Line Tools 的 Swift 模块 bug。

#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    NSImage *image = [NSImage imageWithSystemSymbolName:@"moon.fill"
                              accessibilityDescription:@"DisplayOff 息屏"];
    image.template = YES;
    button.image = image;
    button.toolTip = @"DisplayOff：左键息屏，右键菜单";
    button.target = self;
    button.action = @selector(handleClick);
    [button sendActionOn:(NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp)];
}

- (void)handleClick {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp ||
        (event.modifierFlags & NSEventModifierFlagControl)) {
        [self showMenu];
    } else {
        [self sleepDisplays];
    }
}

- (void)showMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *sleepItem = [[NSMenuItem alloc] initWithTitle:@"立即息屏"
                                                       action:@selector(sleepDisplays)
                                                keyEquivalent:@""];
    sleepItem.target = self;
    [menu addItem:sleepItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *loginItem = [[NSMenuItem alloc] initWithTitle:@"开机自启"
                                                       action:@selector(toggleLoginItem)
                                                keyEquivalent:@""];
    loginItem.target = self;
    loginItem.state = [self isLoginItemEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:loginItem];

    NSMenuItem *aboutItem = [[NSMenuItem alloc] initWithTitle:@"关于 DisplayOff"
                                                       action:@selector(showAbout)
                                                keyEquivalent:@""];
    aboutItem.target = self;
    [menu addItem:aboutItem];

    [menu addItem:[NSMenuItem separatorItem]];
    // target 为 nil → 沿响应链到 NSApp.terminate:
    [menu addItemWithTitle:@"退出 DisplayOff" action:@selector(terminate:) keyEquivalent:@"q"];

    // 临时挂载菜单弹出，随后恢复"左键直接息屏"行为
    self.statusItem.menu = menu;
    [self.statusItem.button performClick:nil];
    self.statusItem.menu = nil;
}

- (void)sleepDisplays {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pmset"];
    task.arguments = @[@"displaysleepnow"];
    NSError *error = nil;
    [task launchAndReturnError:&error];
    if (error) {
        NSLog(@"DisplayOff: pmset displaysleepnow 失败: %@", error);
    }
}

- (BOOL)isLoginItemEnabled {
    if (@available(macOS 13.0, *)) {
        return SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
    }
    return NO;
}

- (void)toggleLoginItem {
    if (@available(macOS 13.0, *)) {
        NSError *error = nil;
        if (SMAppService.mainAppService.status == SMAppServiceStatusEnabled) {
            [SMAppService.mainAppService unregisterAndReturnError:&error];
        } else {
            [SMAppService.mainAppService registerAndReturnError:&error];
        }
        if (error) {
            NSLog(@"DisplayOff: 开机自启设置失败: %@", error);
            [NSApp activateIgnoringOtherApps:YES];
            NSAlert *alert = [[NSAlert alloc] init];
            alert.messageText = @"开机自启设置失败";
            alert.informativeText = [NSString stringWithFormat:
                @"%@\n可在 系统设置 > 通用 > 登录项 中手动管理。",
                error.localizedDescription];
            [alert runModal];
        }
    }
}

- (void)showAbout {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"DisplayOff 1.0.0";
    alert.informativeText =
        @"菜单栏一键息屏：左键点击图标关闭所有显示器背光，移动鼠标或按键盘即可唤醒。\n"
        @"系统保持运行，不进入睡眠。\n\n"
        @"原理：pmset displaysleepnow（macOS 原生）。\n"
        @"已知特性：个别显示器待机时会短暂拉低 HPD，唤醒后可能出现窗口位置变化"
        @"（详见项目 docs 调研报告）。";
    [alert addButtonWithTitle:@"好"];
    [alert runModal];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}