// Run the real AppKit event loop in its own process: closing the last window
// must terminate the process, not merely make a delegate method return YES.
#define TEAGIT_TESTING 1
#define main TeaGitApplicationMain
#import "../Sources/main.m"
#undef main

static void Require(BOOL condition,const char *message) {
    if(!condition) {fprintf(stderr,"FAIL: %s\n",message);exit(1);}
}

@interface TGLifecycleTestDelegate : TGAppDelegate
@property(nonatomic) BOOL closingLastWindow;
@property(nonatomic,strong) NSWindow *originalWindow;
@property(nonatomic,strong) TGGraphCanvasView *originalGraph;
@end

@implementation TGLifecycleTestDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self buildWindow];[self.window makeKeyAndOrderFront:nil];
    self.originalWindow=self.window;self.originalGraph=self.graphView;
    self.repoPath=@"/synthetic/lifecycle-repository";self.graphView.selectedRow=7;
    [self.graphScrollView setMagnification:0.8];
    [self showGraphText:@"Read-only lifecycle fixture" title:@"TeaGit window test"];
    [self.window performClose:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        Require(!self.window.visible,"Closing the main window actually hides it");
        Require(self.graphDetailWindows.lastObject.visible,"An open detail window keeps the app running");
        [self applicationShouldHandleReopen:NSApp hasVisibleWindows:YES];
        Require(self.window.visible && self.window==self.originalWindow,"Reopen restores the same main window while a detail window is visible");
        Require(self.graphView==self.originalGraph && self.graphView.selectedRow==7 && [self.repoPath isEqual:@"/synthetic/lifecycle-repository"] && fabs(self.graphScrollView.magnification-0.8)<0.001,"Reopen preserves repository, selection, graph and zoom");
        [self.graphDetailWindows.lastObject close];
        Require(self.graphDetailWindows.count==0,"Closing detail windows still cleans up their ownership");
        [self.window miniaturize:nil];
        [self performSelector:@selector(checkMinimizedWindow) withObject:nil afterDelay:0.2];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        fprintf(stderr,"FAIL: Lifecycle timeout; closingLastWindow=%d\n",self.closingLastWindow);
        for(NSWindow *window in NSApp.windows) fprintf(stderr,"  %s: visible=%d minimized=%d\n",window.title.UTF8String,window.visible,window.miniaturized);
        exit(1);
    });
}
- (void)checkMinimizedWindow {
    Require(self.window.miniaturized,"Fixture minimizes the real main window");
    [self applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
    // Let AppKit complete its deminiaturization animation before closing again.
    [self performSelector:@selector(checkRestoredWindow) withObject:nil afterDelay:0.7];
}
- (void)checkRestoredWindow {
    Require(!self.window.miniaturized && self.window.visible,"Reopen restores a minimized window");
    [self.window orderOut:nil];
    [self applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
    Require(self.window.visible && self.window==self.originalWindow,"Reopen restores a hidden window without rebuilding it");
    [self performSelector:@selector(closeFinalWindow) withObject:nil afterDelay:0.2];
}
- (void)closeFinalWindow {
    self.closingLastWindow=YES;
    [self.window performClose:nil];
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    Require(self.closingLastWindow,"The application must not quit while another window is open");
    Require(!self.window.visible,"The last window is closed when AppKit terminates");
    puts("Window lifecycle: close/reopen, preserved state, minimize/restore and actual last-window termination: PASS");
    fflush(stdout);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *application=NSApplication.sharedApplication;
        application.activationPolicy=NSApplicationActivationPolicyRegular;
        TGLifecycleTestDelegate *delegate=[TGLifecycleTestDelegate new];application.delegate=delegate;
        [application run];
        // A stopped run loop is not a successful application termination.
        return 1;
    }
}
