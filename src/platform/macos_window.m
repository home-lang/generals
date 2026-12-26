// macOS Window Implementation in Objective-C
// Simple C-compatible wrapper for Cocoa windowing

#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdbool.h>

typedef struct {
    void *ns_app;
    void *ns_window;
    bool should_close;
    // Keyboard state (held)
    bool key_up;
    bool key_down;
    bool key_left;
    bool key_right;
    bool key_w;
    bool key_a;
    bool key_s;
    bool key_d;
    // Number keys (for unit groups)
    bool key_1;
    bool key_2;
    bool key_3;
    bool key_4;
    bool key_5;
    bool key_6;
    bool key_7;
    bool key_8;
    bool key_9;
    bool key_0;
    // Modifier keys
    bool key_ctrl;
    bool key_shift;
    bool key_alt;
    // Number key pressed this frame (for one-shot detection)
    int8_t number_key_pressed;  // -1 if none, 0-9 if pressed this frame
    // One-shot action keys (reset each frame)
    bool key_space_pressed;
    bool key_escape_pressed;
    bool key_tab_pressed;
    bool key_delete_pressed;
    bool key_p_pressed;
    bool key_f_pressed;
    bool key_m_pressed;
    bool key_h_pressed;
    bool key_g_pressed;
    bool key_x_pressed;
    bool key_r_pressed;
    bool key_q_pressed;
    bool key_e_pressed;
    bool key_z_pressed;
    bool key_c_pressed;
    bool key_v_pressed;
    bool key_b_pressed;
    bool key_n_pressed;
    bool key_k_pressed;
    bool key_i_pressed;
    bool key_t_pressed;
    bool key_l_pressed;
    bool key_u_pressed;
    bool key_j_pressed;
    bool key_y_pressed;
    bool key_o_pressed;
    bool key_slash_pressed;
    bool key_f1_pressed;
    bool key_f2_pressed;
    bool key_f3_pressed;
    bool key_f4_pressed;
    bool key_f5_pressed;
    bool key_f6_pressed;
    bool key_f7_pressed;
    bool key_plus_pressed;
    bool key_minus_pressed;
    bool key_lbracket_pressed;
    bool key_rbracket_pressed;
    bool key_enter_pressed;
    // Mouse button state
    bool mouse_left_down;
    bool mouse_right_down;
    bool mouse_middle_down;
    bool mouse_left_clicked;        // True for one frame when clicked
    bool mouse_right_clicked;       // True for one frame when clicked
    bool mouse_left_double_clicked; // True for one frame on double click
    // Trackpad / wheel scroll deltas for smooth panning
    float scroll_delta_x;
    float scroll_delta_y;
    // Live content view size
    float width;
    float height;
} MacOSWindow;

// Custom view that accepts keyboard input and works with Metal layer
@interface GameView : NSView
@end

@implementation GameView

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (BOOL)canBecomeKeyView {
    return YES;
}

- (BOOL)wantsUpdateLayer {
    return YES;
}

- (void)keyDown:(NSEvent *)event {
    // Don't call super - this prevents the beep sound
    // The event is handled in poll_events
}

- (void)keyUp:(NSEvent *)event {
    // Don't call super
}

- (void)mouseDown:(NSEvent *)event {
    // Make this view the first responder when clicked
    [[self window] makeFirstResponder:self];
    [super mouseDown:event];
}

@end

// Custom window that accepts key events
@interface GameWindow : NSWindow
@end

@implementation GameWindow

- (BOOL)canBecomeKeyWindow {
    return YES;
}

- (BOOL)canBecomeMainWindow {
    return YES;
}

@end

// Application & window delegate for menu actions and clean shutdown
@interface GameAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (nonatomic, assign) BOOL shouldRestartGame;
@property (nonatomic, assign) BOOL shouldNewGame;
@property (nonatomic, assign) BOOL shouldPauseGame;
@property (nonatomic, assign) BOOL shouldSelectAll;
@property (nonatomic, assign) BOOL windowClosed;
@property (nonatomic, assign) BOOL didResignKey;
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign) float gameSpeed;  // 1.0 = normal, 0.5 = slow, 2.0 = fast
@property (nonatomic, assign) BOOL showFogOfWar;
@property (nonatomic, assign) BOOL showHealthBars;
@property (nonatomic, assign) BOOL showMinimap;
@property (nonatomic, strong) NSMenuItem *pauseMenuItem;
@end

@implementation GameAppDelegate

- (instancetype)init {
    self = [super init];
    if (self) {
        _gameSpeed = 1.0f;
        _showFogOfWar = YES;
        _showHealthBars = YES;
        _showMinimap = YES;
        _isPaused = NO;
        _shouldSelectAll = NO;
        _windowClosed = NO;
        _didResignKey = NO;
    }
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    // Already handled in macos_window_create
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    self.windowClosed = YES;
    return YES;
}

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    self.windowClosed = YES;
}

- (void)windowDidResignKey:(NSNotification *)notification {
    (void)notification;
    self.didResignKey = YES;
}

- (void)terminate:(id)sender {
    (void)sender;
    self.windowClosed = YES;
}

- (void)newGame:(id)sender {
    (void)sender;
    self.shouldNewGame = YES;
}

- (void)restartGame:(id)sender {
    (void)sender;
    self.shouldRestartGame = YES;
}

- (void)pauseGame:(id)sender {
    (void)sender;
    self.isPaused = !self.isPaused;
    self.shouldPauseGame = YES;
    if (self.pauseMenuItem) {
        [self.pauseMenuItem setTitle:self.isPaused ? @"Resume" : @"Pause"];
    }
}

- (void)setSpeedSlow:(id)sender {
    (void)sender;
    self.gameSpeed = 0.5f;
}

- (void)setSpeedNormal:(id)sender {
    (void)sender;
    self.gameSpeed = 1.0f;
}

- (void)setSpeedFast:(id)sender {
    (void)sender;
    self.gameSpeed = 2.0f;
}

- (void)setSpeedVeryFast:(id)sender {
    (void)sender;
    self.gameSpeed = 4.0f;
}

- (void)toggleFogOfWar:(id)sender {
    (void)sender;
    self.showFogOfWar = !self.showFogOfWar;
}

- (void)toggleHealthBars:(id)sender {
    (void)sender;
    self.showHealthBars = !self.showHealthBars;
}

- (void)toggleMinimap:(id)sender {
    (void)sender;
    self.showMinimap = !self.showMinimap;
}

- (void)selectAllUnits:(id)sender {
    (void)sender;
    self.shouldSelectAll = YES;
}

- (void)showControls:(id)sender {
    (void)sender;
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:@"Controls"];
    [alert setInformativeText:
        @"Camera:\n"
        @"  WASD / Arrow Keys / Trackpad Scroll / Edge Scroll - Pan camera\n"
        @"  Middle Mouse Drag / Minimap Click - Pan camera\n"
        @"  H - Center on Command Center | Space - Jump to Last Alert\n"
        @"\n"
        @"Unit Control:\n"
        @"  Left Click / Drag - Select / Smart Box Select\n"
        @"  Double Click - Select all of same unit type\n"
        @"  Shift+Click - Add to selection | Queue 5x Units | Chain-Place Buildings\n"
        @"  Right Click - Move / Attack / Harvest / Build / Rally\n"
        @"  G + Click or Shift+Right Click - Attack-Move | J + Click - Patrol Route\n"
        @"  K - Hold Position | L - Cycle Formation | T - Scatter | R / Shift+R - Retreat\n"
        @"  X - Stop | Tab - Cycle workers/buildings (Rear flank shots deal +35% dmg!)\n"
        @"\n"
        @"Control Groups & Generals Powers:\n"
        @"  Ctrl+1-9 or Option+1-9 - Assign group | 1-9 - Recall (2x to center)\n"
        @"  V - Spy Satellite | U - Emergency Repair | B - Faction Superweapon Strike\n"
        @"\n"
        @"Buildings & Game:\n"
        @"  F1/F2/F3/F4 - Select HQ / Barracks / War Factory / Supply Center (2x centers)\n"
        @"  Q/E/Z/C - Quick-build/train slots 1-4 | R-Click Site - Cancel (75% refund)\n"
        @"  R - Repair selected building | Delete - Sell building\n"
        @"  ? - Controls Overlay | I - Intel | N - Next Track | P/Esc - Pause | +/- Speed | F - Fog | M/[/] - Audio"];
    [alert setAlertStyle:NSAlertStyleInformational];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
}

- (void)showAbout:(id)sender {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:@"Generals"];
    [alert setInformativeText:
        @"A C&C Generals Zero Hour inspired RTS game\n\n"
        @"Built with Zig and Metal\n\n"
        @"Version 0.1.0\n\n"
        @"Features:\n"
        @"• 3 Factions: China, USA, GLA\n"
        @"• Unit production and combat\n"
        @"• Resource gathering\n"
        @"• Building construction\n"
        @"• AI opponent\n"
        @"• Fog of War"];
    [alert setAlertStyle:NSAlertStyleInformational];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
}

@end

// Create the application menu bar
static void setupMenuBar(NSApplication *app, GameAppDelegate *delegate) {
    // Create main menu bar
    NSMenu *menuBar = [[NSMenu alloc] init];
    [app setMainMenu:menuBar];

    // === App Menu (Generals) ===
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:appMenuItem];

    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenuItem setSubmenu:appMenu];

    // About
    NSMenuItem *aboutItem = [[NSMenuItem alloc] initWithTitle:@"About Generals"
                                                       action:@selector(showAbout:)
                                                keyEquivalent:@""];
    [aboutItem setTarget:delegate];
    [appMenu addItem:aboutItem];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Hide
    NSMenuItem *hideItem = [[NSMenuItem alloc] initWithTitle:@"Hide Generals"
                                                      action:@selector(hide:)
                                               keyEquivalent:@"h"];
    [appMenu addItem:hideItem];

    // Hide Others
    NSMenuItem *hideOthersItem = [[NSMenuItem alloc] initWithTitle:@"Hide Others"
                                                            action:@selector(hideOtherApplications:)
                                                     keyEquivalent:@"h"];
    [hideOthersItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagOption];
    [appMenu addItem:hideOthersItem];

    // Show All
    NSMenuItem *showAllItem = [[NSMenuItem alloc] initWithTitle:@"Show All"
                                                         action:@selector(unhideAllApplications:)
                                                  keyEquivalent:@""];
    [appMenu addItem:showAllItem];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Quit
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Generals"
                                                      action:@selector(terminate:)
                                               keyEquivalent:@"q"];
    [quitItem setTarget:delegate];
    [appMenu addItem:quitItem];

    // === Game Menu ===
    NSMenuItem *gameMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:gameMenuItem];

    NSMenu *gameMenu = [[NSMenu alloc] initWithTitle:@"Game"];
    [gameMenuItem setSubmenu:gameMenu];

    // New Game
    NSMenuItem *newGameItem = [[NSMenuItem alloc] initWithTitle:@"New Game"
                                                         action:@selector(newGame:)
                                                  keyEquivalent:@"n"];
    [newGameItem setTarget:delegate];
    [gameMenu addItem:newGameItem];

    // Restart
    NSMenuItem *restartItem = [[NSMenuItem alloc] initWithTitle:@"Restart"
                                                         action:@selector(restartGame:)
                                                  keyEquivalent:@"r"];
    [restartItem setTarget:delegate];
    [gameMenu addItem:restartItem];

    [gameMenu addItem:[NSMenuItem separatorItem]];

    // Pause/Resume
    NSMenuItem *pauseItem = [[NSMenuItem alloc] initWithTitle:@"Pause"
                                                       action:@selector(pauseGame:)
                                                keyEquivalent:@"p"];
    [pauseItem setTarget:delegate];
    delegate.pauseMenuItem = pauseItem;
    [gameMenu addItem:pauseItem];

    [gameMenu addItem:[NSMenuItem separatorItem]];

    // Game Speed Submenu
    NSMenuItem *speedMenuItem = [[NSMenuItem alloc] initWithTitle:@"Game Speed"
                                                           action:nil
                                                    keyEquivalent:@""];
    NSMenu *speedMenu = [[NSMenu alloc] initWithTitle:@"Game Speed"];
    [speedMenuItem setSubmenu:speedMenu];
    [gameMenu addItem:speedMenuItem];

    NSMenuItem *slowItem = [[NSMenuItem alloc] initWithTitle:@"Slow (0.5x)"
                                                      action:@selector(setSpeedSlow:)
                                               keyEquivalent:@"["];
    [slowItem setTarget:delegate];
    [speedMenu addItem:slowItem];

    NSMenuItem *normalItem = [[NSMenuItem alloc] initWithTitle:@"Normal (1.0x)"
                                                        action:@selector(setSpeedNormal:)
                                                 keyEquivalent:@"\\"];
    [normalItem setTarget:delegate];
    [speedMenu addItem:normalItem];

    NSMenuItem *fastItem = [[NSMenuItem alloc] initWithTitle:@"Fast (2.0x)"
                                                      action:@selector(setSpeedFast:)
                                               keyEquivalent:@"]"];
    [fastItem setTarget:delegate];
    [speedMenu addItem:fastItem];

    NSMenuItem *veryFastItem = [[NSMenuItem alloc] initWithTitle:@"Very Fast (4.0x)"
                                                          action:@selector(setSpeedVeryFast:)
                                                   keyEquivalent:@""];
    [veryFastItem setTarget:delegate];
    [speedMenu addItem:veryFastItem];

    // === Edit Menu ===
    NSMenuItem *editMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:editMenuItem];

    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenuItem setSubmenu:editMenu];

    // Select All
    NSMenuItem *selectAllItem = [[NSMenuItem alloc] initWithTitle:@"Select All Units"
                                                           action:@selector(selectAllUnits:)
                                                    keyEquivalent:@"a"];
    [selectAllItem setTarget:delegate];
    [editMenu addItem:selectAllItem];

    // === View Menu ===
    NSMenuItem *viewMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:viewMenuItem];

    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    [viewMenuItem setSubmenu:viewMenu];

    // Toggle Fog of War
    NSMenuItem *fogItem = [[NSMenuItem alloc] initWithTitle:@"Toggle Fog of War"
                                                     action:@selector(toggleFogOfWar:)
                                              keyEquivalent:@"f"];
    [fogItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
    [fogItem setTarget:delegate];
    [viewMenu addItem:fogItem];

    // Toggle Health Bars
    NSMenuItem *healthItem = [[NSMenuItem alloc] initWithTitle:@"Toggle Health Bars"
                                                        action:@selector(toggleHealthBars:)
                                                 keyEquivalent:@"b"];
    [healthItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
    [healthItem setTarget:delegate];
    [viewMenu addItem:healthItem];

    // Toggle Minimap
    NSMenuItem *minimapItem = [[NSMenuItem alloc] initWithTitle:@"Toggle Minimap"
                                                         action:@selector(toggleMinimap:)
                                                  keyEquivalent:@"m"];
    [minimapItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagShift];
    [minimapItem setTarget:delegate];
    [viewMenu addItem:minimapItem];

    // === Window Menu ===
    NSMenuItem *windowMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:windowMenuItem];

    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
    [windowMenuItem setSubmenu:windowMenu];

    // Minimize
    NSMenuItem *minimizeItem = [[NSMenuItem alloc] initWithTitle:@"Minimize"
                                                          action:@selector(performMiniaturize:)
                                                   keyEquivalent:@"m"];
    [windowMenu addItem:minimizeItem];

    // Zoom
    NSMenuItem *zoomItem = [[NSMenuItem alloc] initWithTitle:@"Zoom"
                                                      action:@selector(performZoom:)
                                               keyEquivalent:@""];
    [windowMenu addItem:zoomItem];

    [windowMenu addItem:[NSMenuItem separatorItem]];

    // Enter Full Screen
    NSMenuItem *fullscreenItem = [[NSMenuItem alloc] initWithTitle:@"Enter Full Screen"
                                                            action:@selector(toggleFullScreen:)
                                                     keyEquivalent:@"f"];
    [fullscreenItem setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagControl];
    [windowMenu addItem:fullscreenItem];

    [windowMenu addItem:[NSMenuItem separatorItem]];

    // Bring All to Front
    NSMenuItem *bringToFrontItem = [[NSMenuItem alloc] initWithTitle:@"Bring All to Front"
                                                              action:@selector(arrangeInFront:)
                                                       keyEquivalent:@""];
    [windowMenu addItem:bringToFrontItem];

    // Set the window menu for proper window management
    [app setWindowsMenu:windowMenu];

    // === Help Menu ===
    NSMenuItem *helpMenuItem = [[NSMenuItem alloc] init];
    [menuBar addItem:helpMenuItem];

    NSMenu *helpMenu = [[NSMenu alloc] initWithTitle:@"Help"];
    [helpMenuItem setSubmenu:helpMenu];

    // Controls
    NSMenuItem *controlsItem = [[NSMenuItem alloc] initWithTitle:@"Controls"
                                                          action:@selector(showControls:)
                                                   keyEquivalent:@"/"];
    [controlsItem setTarget:delegate];
    [helpMenu addItem:controlsItem];

    // Set the help menu
    [app setHelpMenu:helpMenu];

    NSLog(@"[Menu] Menu bar setup complete with Game, Edit, View, Window, Help menus");
}

// Global app delegate for menu state access
static GameAppDelegate *g_appDelegate = nil;

// Create a window
MacOSWindow macos_window_create(const char *title, uint32_t width, uint32_t height, bool resizable) {
    @autoreleasepool {
        NSLog(@"macos_window_create: Creating window '%s' (%ux%u)", title, width, height);

        // CRITICAL: For command-line apps to show GUI on macOS
        // Must transform to regular app BEFORE creating window
        NSApplication *app = [NSApplication sharedApplication];

        // Transform process to foreground app (required for CLI apps)
        ProcessSerialNumber psn = { 0, kCurrentProcess };
        TransformProcessType(&psn, kProcessTransformToForegroundApplication);

        [app setActivationPolicy:NSApplicationActivationPolicyRegular];

        // Create and set app delegate
        g_appDelegate = [[GameAppDelegate alloc] init];
        [app setDelegate:g_appDelegate];

        // Setup menu bar
        setupMenuBar(app, g_appDelegate);

        // Finish launching immediately
        if (![app isRunning]) {
            [app finishLaunching];
        }

        // Create window style mask
        NSWindowStyleMask styleMask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable;
        if (resizable) {
            styleMask |= NSWindowStyleMaskResizable;
        }

        // Create window using custom GameWindow class
        NSRect frame = NSMakeRect(100, 100, width, height);
        GameWindow *window = [[GameWindow alloc] initWithContentRect:frame
                                                           styleMask:styleMask
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];

        // Prevent the window from being released when closed
        [window setReleasedWhenClosed:NO];
        [window setDelegate:g_appDelegate];
        [window setMinSize:NSMakeSize(800, 600)];

        // Set title
        [window setTitle:[NSString stringWithUTF8String:title]];

        // Set window to accept mouse moved events
        [window setAcceptsMouseMovedEvents:YES];

        // Make the window opaque and have a shadow
        [window setOpaque:YES];
        [window setHasShadow:YES];
        [window setBackgroundColor:[NSColor blackColor]];

        // Create and set custom content view that accepts keyboard input
        GameView *gameView = [[GameView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
        [window setContentView:gameView];

        // Center window
        [window center];

        NSLog(@"macos_window_create: Window created at frame: %@", NSStringFromRect([window frame]));

        MacOSWindow result;
        memset(&result, 0, sizeof(result));
        result.ns_app = (__bridge_retained void *)app;
        result.ns_window = (__bridge_retained void *)window;
        result.number_key_pressed = -1;
        result.width = (float)width;
        result.height = (float)height;

        return result;
    }
}

// Show window
void macos_window_show(MacOSWindow *window) {
    @autoreleasepool {
        NSWindow *ns_window = (__bridge NSWindow *)window->ns_window;
        NSApplication *app = (__bridge NSApplication *)window->ns_app;

        NSLog(@"macos_window_show: Showing window %@", ns_window);

        // Reset window to normal level (not floating)
        [ns_window setLevel:NSNormalWindowLevel];

        // Make the window key and bring to front
        [ns_window makeKeyAndOrderFront:nil];

        // Make the content view first responder for keyboard input
        [[ns_window contentView] becomeFirstResponder];
        [ns_window makeFirstResponder:[ns_window contentView]];

        // Activate the application to bring it to foreground
        [app activateIgnoringOtherApps:YES];

        // Process any pending events immediately
        NSEvent *event;
        while ((event = [app nextEventMatchingMask:NSEventMaskAny
                                         untilDate:[NSDate distantPast]
                                            inMode:NSDefaultRunLoopMode
                                           dequeue:YES])) {
            [app sendEvent:event];
        }

        // Log window state
        NSLog(@"macos_window_show: Window visible: %d, key: %d, frame: %@",
              [ns_window isVisible], [ns_window isKeyWindow], NSStringFromRect([ns_window frame]));
    }
}

// Hide window
void macos_window_hide(MacOSWindow *window) {
    @autoreleasepool {
        NSWindow *ns_window = (__bridge NSWindow *)window->ns_window;
        [ns_window orderOut:nil];
    }
}

// Poll events - returns false if should quit
bool macos_window_poll_events(MacOSWindow *window) {
    @autoreleasepool {
        NSApplication *app = (__bridge NSApplication *)window->ns_app;
        NSWindow *ns_window = (__bridge NSWindow *)window->ns_window;

        if (g_appDelegate && g_appDelegate.windowClosed) {
            window->should_close = true;
            return false;
        }

        // Clear held keys & mouse buttons when window loses focus so camera never gets stuck panning!
        if (g_appDelegate && g_appDelegate.didResignKey) {
            g_appDelegate.didResignKey = NO;
            window->key_up = false;
            window->key_down = false;
            window->key_left = false;
            window->key_right = false;
            window->key_w = false;
            window->key_a = false;
            window->key_s = false;
            window->key_d = false;
            window->mouse_left_down = false;
            window->mouse_right_down = false;
            window->mouse_middle_down = false;
        }

        if (ns_window) {
            NSRect contentRect = [[ns_window contentView] frame];
            window->width = (float)contentRect.size.width;
            window->height = (float)contentRect.size.height;
        }

        // Reset one-shot flags at the start of each frame
        window->mouse_left_clicked = false;
        window->mouse_right_clicked = false;
        window->mouse_left_double_clicked = false;
        window->number_key_pressed = -1;
        window->key_space_pressed = false;
        window->key_escape_pressed = false;
        window->key_tab_pressed = false;
        window->key_delete_pressed = false;
        window->key_p_pressed = false;
        window->key_f_pressed = false;
        window->key_m_pressed = false;
        window->key_h_pressed = false;
        window->key_g_pressed = false;
        window->key_x_pressed = false;
        window->key_r_pressed = false;
        window->key_q_pressed = false;
        window->key_e_pressed = false;
        window->key_z_pressed = false;
        window->key_c_pressed = false;
        window->key_v_pressed = false;
        window->key_b_pressed = false;
        window->key_n_pressed = false;
        window->key_k_pressed = false;
        window->key_i_pressed = false;
        window->key_t_pressed = false;
        window->key_l_pressed = false;
        window->key_u_pressed = false;
        window->key_j_pressed = false;
        window->key_y_pressed = false;
        window->key_o_pressed = false;
        window->key_slash_pressed = false;
        window->key_f1_pressed = false;
        window->key_f2_pressed = false;
        window->key_f3_pressed = false;
        window->key_f4_pressed = false;
        window->key_f5_pressed = false;
        window->key_f6_pressed = false;
        window->key_f7_pressed = false;
        window->key_plus_pressed = false;
        window->key_minus_pressed = false;
        window->key_lbracket_pressed = false;
        window->key_rbracket_pressed = false;
        window->key_enter_pressed = false;
        window->scroll_delta_x = 0.0f;
        window->scroll_delta_y = 0.0f;

        // Update modifier key state from current flags
        NSUInteger modFlags = [NSEvent modifierFlags];
        window->key_ctrl = (modFlags & NSEventModifierFlagControl) != 0;
        window->key_shift = (modFlags & NSEventModifierFlagShift) != 0;
        window->key_alt = (modFlags & NSEventModifierFlagOption) != 0;

        while (true) {
            NSEvent *event = [app nextEventMatchingMask:NSEventMaskAny
                                              untilDate:nil
                                                 inMode:NSDefaultRunLoopMode
                                                dequeue:YES];

            if (event == nil) {
                break;
            }

            // Handle keyboard events
            if (event.type == NSEventTypeKeyDown) {
                NSUInteger flags = [event modifierFlags];
                bool hasCmd = (flags & NSEventModifierFlagCommand) != 0;
                if (hasCmd) {
                    if ([[event charactersIgnoringModifiers] isEqualToString:@"q"]) {
                        window->should_close = true;
                        return false;
                    }
                    // Let menu bar handle Command shortcuts cleanly
                    [app sendEvent:event];
                    continue;
                }

                // Track arrow keys and WASD
                unsigned short keyCode = [event keyCode];
                if (keyCode == 126) window->key_up = true;      // Up arrow
                if (keyCode == 125) window->key_down = true;    // Down arrow
                if (keyCode == 123) window->key_left = true;    // Left arrow
                if (keyCode == 124) window->key_right = true;   // Right arrow
                if (keyCode == 13) window->key_w = true;        // W
                if (keyCode == 0) window->key_a = true;         // A
                if (keyCode == 1) window->key_s = true;         // S
                if (keyCode == 2) window->key_d = true;         // D

                // Ignore key repeat for one-shot action keys
                if (![event isARepeat]) {
                    // Number keys (top row: 18=1, 19=2, 20=3, 21=4, 23=5, 22=6, 26=7, 28=8, 25=9, 29=0)
                    if (keyCode == 18) { window->key_1 = true; window->number_key_pressed = 1; }
                    if (keyCode == 19) { window->key_2 = true; window->number_key_pressed = 2; }
                    if (keyCode == 20) { window->key_3 = true; window->number_key_pressed = 3; }
                    if (keyCode == 21) { window->key_4 = true; window->number_key_pressed = 4; }
                    if (keyCode == 23) { window->key_5 = true; window->number_key_pressed = 5; }
                    if (keyCode == 22) { window->key_6 = true; window->number_key_pressed = 6; }
                    if (keyCode == 26) { window->key_7 = true; window->number_key_pressed = 7; }
                    if (keyCode == 28) { window->key_8 = true; window->number_key_pressed = 8; }
                    if (keyCode == 25) { window->key_9 = true; window->number_key_pressed = 9; }
                    if (keyCode == 29) { window->key_0 = true; window->number_key_pressed = 0; }

                    // RTS action keys (macOS virtual key codes)
                    if (keyCode == 49) window->key_space_pressed = true;   // Space
                    if (keyCode == 53) window->key_escape_pressed = true;  // Escape
                    if (keyCode == 48) window->key_tab_pressed = true;     // Tab
                    if (keyCode == 51 || keyCode == 117) window->key_delete_pressed = true; // Backspace / Forward Delete
                    if (keyCode == 35) window->key_p_pressed = true;       // P
                    if (keyCode == 3)  window->key_f_pressed = true;       // F
                    if (keyCode == 46) window->key_m_pressed = true;       // M
                    if (keyCode == 4)  window->key_h_pressed = true;       // H
                    if (keyCode == 5)  window->key_g_pressed = true;       // G
                    if (keyCode == 7)  window->key_x_pressed = true;       // X
                    if (keyCode == 15) window->key_r_pressed = true;       // R
                    if (keyCode == 12) window->key_q_pressed = true;       // Q
                    if (keyCode == 14) window->key_e_pressed = true;       // E
                    if (keyCode == 6)  window->key_z_pressed = true;       // Z
                    if (keyCode == 8)  window->key_c_pressed = true;       // C
                    if (keyCode == 9)  window->key_v_pressed = true;       // V
                    if (keyCode == 11) window->key_b_pressed = true;       // B
                    if (keyCode == 45) window->key_n_pressed = true;       // N
                    if (keyCode == 40) window->key_k_pressed = true;       // K (Hold Position)
                    if (keyCode == 34) window->key_i_pressed = true;       // I (Tactical Intel)
                    if (keyCode == 17) window->key_t_pressed = true;       // T (Scatter!)
                    if (keyCode == 37) window->key_l_pressed = true;       // L (Cycle Formation)
                    if (keyCode == 32) window->key_u_pressed = true;       // U (Unload Garrison/Tunnel)
                    if (keyCode == 38) window->key_j_pressed = true;       // J (Patrol Mode)
                    if (keyCode == 16) window->key_y_pressed = true;       // Y (Cycle Idle Dozer/Worker)
                    if (keyCode == 31) window->key_o_pressed = true;       // O (Save .rep Replay)
                    if (keyCode == 44) window->key_slash_pressed = true;   // / or ? (In-Game Controls Help)
                    if (keyCode == 122) window->key_f1_pressed = true;     // F1 (Command Center)
                    if (keyCode == 120) window->key_f2_pressed = true;     // F2 (Barracks)
                    if (keyCode == 99)  window->key_f3_pressed = true;     // F3 (War Factory)
                    if (keyCode == 118) window->key_f4_pressed = true;     // F4 (Switch Map)
                    if (keyCode == 96)  window->key_f5_pressed = true;     // F5 (Cycle Strategy Battle Plan)
                    if (keyCode == 97)  window->key_f6_pressed = true;     // F6 (Train Faction Hero Unit)
                    if (keyCode == 98)  window->key_f7_pressed = true;     // F7 (Toggle Telemetry Profiler HUD)
                    if (keyCode == 24 || keyCode == 69) window->key_plus_pressed = true;  // = / + / Numpad +
                    if (keyCode == 27 || keyCode == 78) window->key_minus_pressed = true; // - / Numpad -
                    if (keyCode == 33) window->key_lbracket_pressed = true;               // [ (Volume Down)
                    if (keyCode == 30) window->key_rbracket_pressed = true;               // ] (Volume Up)
                    if (keyCode == 36 || keyCode == 76) window->key_enter_pressed = true; // Return / Enter
                }
            } else if (event.type == NSEventTypeKeyUp) {
                // Release keys
                unsigned short keyCode = [event keyCode];
                if (keyCode == 126) window->key_up = false;
                if (keyCode == 125) window->key_down = false;
                if (keyCode == 123) window->key_left = false;
                if (keyCode == 124) window->key_right = false;
                if (keyCode == 13) window->key_w = false;
                if (keyCode == 0) window->key_a = false;
                if (keyCode == 1) window->key_s = false;
                if (keyCode == 2) window->key_d = false;

                // Number keys release
                if (keyCode == 18) window->key_1 = false;
                if (keyCode == 19) window->key_2 = false;
                if (keyCode == 20) window->key_3 = false;
                if (keyCode == 21) window->key_4 = false;
                if (keyCode == 23) window->key_5 = false;
                if (keyCode == 22) window->key_6 = false;
                if (keyCode == 26) window->key_7 = false;
                if (keyCode == 28) window->key_8 = false;
                if (keyCode == 25) window->key_9 = false;
                if (keyCode == 29) window->key_0 = false;
            } else if (event.type == NSEventTypeLeftMouseDown) {
                // Only count clicks inside content view (not titlebar / resize handles)
                NSPoint pt = [event locationInWindow];
                NSRect contentRect = ns_window ? [[ns_window contentView] frame] : NSZeroRect;
                if (NSPointInRect(pt, contentRect)) {
                    window->mouse_left_down = true;
                    window->mouse_left_clicked = true;
                    if ([event clickCount] >= 2) {
                        window->mouse_left_double_clicked = true;
                    }
                }
            } else if (event.type == NSEventTypeLeftMouseUp) {
                window->mouse_left_down = false;
            } else if (event.type == NSEventTypeRightMouseDown) {
                NSPoint pt = [event locationInWindow];
                NSRect contentRect = ns_window ? [[ns_window contentView] frame] : NSZeroRect;
                if (NSPointInRect(pt, contentRect)) {
                    window->mouse_right_down = true;
                    window->mouse_right_clicked = true;
                }
            } else if (event.type == NSEventTypeRightMouseUp) {
                window->mouse_right_down = false;
            } else if (event.type == NSEventTypeOtherMouseDown) {
                window->mouse_middle_down = true;
            } else if (event.type == NSEventTypeOtherMouseUp) {
                window->mouse_middle_down = false;
            } else if (event.type == NSEventTypeScrollWheel) {
                window->scroll_delta_x += (float)[event scrollingDeltaX];
                window->scroll_delta_y += (float)[event scrollingDeltaY];
            }

            [app sendEvent:event];
        }

        if (g_appDelegate && g_appDelegate.windowClosed) {
            window->should_close = true;
            return false;
        }

        // Clear held keys & mouse buttons when window loses focus so camera never gets stuck panning!
        if (g_appDelegate && g_appDelegate.didResignKey) {
            g_appDelegate.didResignKey = NO;
            window->key_up = false;
            window->key_down = false;
            window->key_left = false;
            window->key_right = false;
            window->key_w = false;
            window->key_a = false;
            window->key_s = false;
            window->key_d = false;
            window->mouse_left_down = false;
            window->mouse_right_down = false;
            window->mouse_middle_down = false;
        }

        return !window->should_close;
    }
}

// Get native window handle
void *macos_window_get_native_handle(MacOSWindow *window) {
    return window->ns_window;
}

// Get mouse position in window coordinates
void macos_window_get_mouse_position(MacOSWindow *window, float *x, float *y) {
    @autoreleasepool {
        if (!window || !window->ns_window) {
            *x = 0;
            *y = 0;
            return;
        }
        NSWindow *ns_window = (__bridge NSWindow *)window->ns_window;
        if (!ns_window) {
            *x = 0;
            *y = 0;
            return;
        }
        NSPoint mouseLocation = [NSEvent mouseLocation];

        // Convert screen coordinates to window's content view coordinates
        NSPoint windowPoint = [ns_window convertPointFromScreen:mouseLocation];

        // Convert from window coordinates to content view coordinates
        NSView *contentView = [ns_window contentView];
        NSPoint contentPoint = [contentView convertPoint:windowPoint fromView:nil];

        // Flip Y coordinate (macOS uses bottom-left origin, we want top-left)
        NSRect contentRect = [contentView frame];
        contentPoint.y = contentRect.size.height - contentPoint.y;

        *x = (float)contentPoint.x;
        *y = (float)contentPoint.y;
    }
}

// Get keyboard state
void macos_window_get_keyboard_state(MacOSWindow *window,
                                      bool *up, bool *down, bool *left, bool *right,
                                      bool *w, bool *a, bool *s, bool *d) {
    *up = window->key_up;
    *down = window->key_down;
    *left = window->key_left;
    *right = window->key_right;
    *w = window->key_w;
    *a = window->key_a;
    *s = window->key_s;
    *d = window->key_d;
}

// Get mouse button state
void macos_window_get_mouse_button_state(MacOSWindow *window,
                                          bool *left_down, bool *right_down,
                                          bool *left_clicked, bool *right_clicked) {
    *left_down = window->mouse_left_down;
    *right_down = window->mouse_right_down;
    *left_clicked = window->mouse_left_clicked;
    *right_clicked = window->mouse_right_clicked;
}

// Get modifier keys and number key pressed this frame
void macos_window_get_modifier_state(MacOSWindow *window,
                                      bool *ctrl, bool *shift,
                                      int8_t *number_pressed) {
    *ctrl = window->key_ctrl;
    *shift = window->key_shift;
    *number_pressed = window->number_key_pressed;
}

// Destroy window
void macos_window_destroy(MacOSWindow *window) {
    @autoreleasepool {
        if (window->ns_window) {
            NSWindow *ns_window = (__bridge_transfer NSWindow *)window->ns_window;
            [ns_window close];
            window->ns_window = NULL;
        }

        if (window->ns_app) {
            // Don't release the shared NSApplication
            window->ns_app = NULL;
        }
    }
}

// Check if New Game was requested from menu
bool macos_window_should_new_game(void) {
    if (g_appDelegate && g_appDelegate.shouldNewGame) {
        g_appDelegate.shouldNewGame = NO;
        return true;
    }
    return false;
}

// Check if Restart was requested from menu
bool macos_window_should_restart(void) {
    if (g_appDelegate && g_appDelegate.shouldRestartGame) {
        g_appDelegate.shouldRestartGame = NO;
        return true;
    }
    return false;
}

// Check if Pause was toggled from menu
bool macos_window_should_pause(void) {
    if (g_appDelegate && g_appDelegate.shouldPauseGame) {
        g_appDelegate.shouldPauseGame = NO;
        return true;
    }
    return false;
}

// Get paused state
bool macos_window_is_paused(void) {
    if (g_appDelegate) {
        return g_appDelegate.isPaused;
    }
    return false;
}

void macos_window_set_paused(bool paused) {
    if (g_appDelegate) {
        g_appDelegate.isPaused = paused ? YES : NO;
        if (g_appDelegate.pauseMenuItem) {
            [g_appDelegate.pauseMenuItem setTitle:paused ? @"Resume" : @"Pause"];
        }
    }
}

// Get game speed multiplier
float macos_window_get_game_speed(void) {
    if (g_appDelegate) {
        return g_appDelegate.gameSpeed;
    }
    return 1.0f;
}

void macos_window_set_game_speed(float speed) {
    if (g_appDelegate) {
        g_appDelegate.gameSpeed = speed;
    }
}

bool macos_window_show_fog_of_war(void) {
    if (g_appDelegate) {
        return g_appDelegate.showFogOfWar;
    }
    return true;
}

void macos_window_set_fog_of_war(bool enabled) {
    if (g_appDelegate) {
        g_appDelegate.showFogOfWar = enabled ? YES : NO;
    }
}

bool macos_window_show_health_bars(void) {
    if (g_appDelegate) {
        return g_appDelegate.showHealthBars;
    }
    return true;
}

bool macos_window_show_minimap(void) {
    if (g_appDelegate) {
        return g_appDelegate.showMinimap;
    }
    return true;
}

bool macos_window_should_select_all(void) {
    if (g_appDelegate && g_appDelegate.shouldSelectAll) {
        g_appDelegate.shouldSelectAll = NO;
        return true;
    }
    return false;
}

void macos_window_get_size(MacOSWindow *window, float *width, float *height) {
    if (window) {
        *width = window->width > 0 ? window->width : 1280.0f;
        *height = window->height > 0 ? window->height : 720.0f;
    } else {
        *width = 1280.0f;
        *height = 720.0f;
    }
}
