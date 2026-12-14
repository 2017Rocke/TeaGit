// Standalone local text/configuration file comparison.
// This controller intentionally reuses the native TGDiff* renderer so that
// standalone comparisons and Git comparisons have the same visual language.
@interface TGFileCompareController : NSWindowController
@property(nonatomic, copy) NSArray<TGDiffRow *> *rows;
@property(nonatomic, copy) NSArray<NSNumber *> *hunks;
@property(nonatomic, copy) NSString *leftPath;
@property(nonatomic, copy) NSString *rightPath;
@property(nonatomic, copy) NSString *patchText;
@property(nonatomic) BOOL unified;
@property(nonatomic) BOOL syncing;
@property(nonatomic) NSInteger hunkIndex;
@property(nonatomic, strong) TGDiffTextView *leftText;
@property(nonatomic, strong) TGDiffTextView *rightText;
@property(nonatomic, strong) NSScrollView *leftScroll;
@property(nonatomic, strong) NSScrollView *rightScroll;
@property(nonatomic, strong) NSTextField *summary;
@property(nonatomic, strong) NSTextField *position;
@property(nonatomic, strong) NSSegmentedControl *mode;
@property(nonatomic, strong) NSButton *previousButton;
@property(nonatomic, strong) NSButton *nextButton;
- (instancetype)initWithLeftPath:(NSString *)left rightPath:(NSString *)right error:(NSError **)error;
@end

@implementation TGFileCompareController
- (instancetype)initWithLeftPath:(NSString *)left rightPath:(NSString *)right error:(NSError **)error {
    if (!(self=[super initWithWindow:nil])) return nil;
    self.leftPath=left; self.rightPath=right; self.hunkIndex=-1;
    NSString *leftText=[NSString stringWithContentsOfFile:left encoding:NSUTF8StringEncoding error:error];
    if (!leftText) return nil;
    NSString *rightText=[NSString stringWithContentsOfFile:right encoding:NSUTF8StringEncoding error:error];
    if (!rightText) return nil;
    if ([leftText dataUsingEncoding:NSUTF8StringEncoding].length>8*1024*1024 || [rightText dataUsingEncoding:NSUTF8StringEncoding].length>8*1024*1024) {
        if (error) *error=[NSError errorWithDomain:@"TeaGit.FileCompare" code:1 userInfo:@{NSLocalizedDescriptionKey:@"单个文件不能超过 8 MB。"}];
        return nil;
    }
    NSString *patch=[self diffLeft:left right:right error:error];
    if (!patch) return nil;
    self.patchText=patch; self.rows=TGParseDiff(patch);
    [self buildWindow]; [self refreshDisplay];
    return self;
}
- (NSString *)diffLeft:(NSString *)left right:(NSString *)right error:(NSError **)error {
    NSTask *task=[NSTask new]; task.launchPath=@"/usr/bin/diff"; task.arguments=@[@"-U",@"3",@"--",left,right];
    NSPipe *out=[NSPipe pipe], *err=[NSPipe pipe]; task.standardOutput=out; task.standardError=err;
    @try { [task launch]; [task waitUntilExit]; } @catch (NSException *exception) {
        if (error) *error=[NSError errorWithDomain:@"TeaGit.FileCompare" code:2 userInfo:@{NSLocalizedDescriptionKey:exception.reason ?: @"无法运行文件比较。"}]; return nil;
    }
    if (task.terminationStatus>1) {
        NSString *message=[[NSString alloc] initWithData:err.fileHandleForReading.readDataToEndOfFile encoding:NSUTF8StringEncoding];
        if (error) *error=[NSError errorWithDomain:@"TeaGit.FileCompare" code:3 userInfo:@{NSLocalizedDescriptionKey:message.length?message:@"文件比较失败。"}]; return nil;
    }
    NSString *raw=[[NSString alloc] initWithData:out.fileHandleForReading.readDataToEndOfFile encoding:NSUTF8StringEncoding] ?: @"";
    NSArray<NSString *> *lines=[raw componentsSeparatedByString:@"\n"]; NSUInteger start=NSNotFound;
    for(NSUInteger i=0;i<lines.count;i++) if([lines[i] hasPrefix:@"@@ "]) { start=i; break; }
    return start==NSNotFound ? @"" : [[lines subarrayWithRange:NSMakeRange(start,lines.count-start)] componentsJoinedByString:@"\n"];
}
- (NSButton *)button:(NSString *)title action:(SEL)action {
    NSButton *button=[NSButton buttonWithTitle:title target:self action:action]; button.bezelStyle=NSBezelStyleRounded; button.font=[NSFont systemFontOfSize:11]; return button;
}
- (NSScrollView *)scrollForText:(TGDiffTextView **)text side:(NSInteger)side {
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSZeroRect]; scroll.hasVerticalScroller=YES; scroll.hasHorizontalScroller=YES; scroll.autohidesScrollers=YES; scroll.borderType=NSNoBorder; scroll.backgroundColor=NSColor.textBackgroundColor;
    TGDiffTextView *view=[[TGDiffTextView alloc] initWithFrame:NSZeroRect]; view.side=side; scroll.documentView=view; *text=view;
    scroll.contentView.postsBoundsChangedNotifications=YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(fileCompareScrolled:) name:NSViewBoundsDidChangeNotification object:scroll.contentView];
    return scroll;
}
- (void)buildWindow {
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1280,820) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO; window.minSize=NSMakeSize(900,560); window.title=@"文件对比"; self.window=window;
    NSView *content=window.contentView; CGFloat toolbarHeight=78; CGFloat half=content.bounds.size.width/2;
    NSTextField *left=[NSTextField labelWithString:self.leftPath.lastPathComponent]; left.frame=NSMakeRect(18,content.bounds.size.height-42,half-36,20); left.autoresizingMask=NSViewWidthSizable|NSViewMinYMargin; left.toolTip=self.leftPath; [content addSubview:left];
    NSTextField *right=[NSTextField labelWithString:self.rightPath.lastPathComponent]; right.frame=NSMakeRect(half+18,content.bounds.size.height-42,half-36,20); right.autoresizingMask=NSViewWidthSizable|NSViewMinYMargin; right.toolTip=self.rightPath; [content addSubview:right];
    self.summary=[NSTextField labelWithString:@""]; self.summary.frame=NSMakeRect(18,content.bounds.size.height-66,content.bounds.size.width-36,18); self.summary.autoresizingMask=NSViewWidthSizable|NSViewMinYMargin; self.summary.textColor=NSColor.secondaryLabelColor; [content addSubview:self.summary];
    TGDiffTextView *leftText=nil,*rightText=nil; self.leftScroll=[self scrollForText:&leftText side:0]; self.rightScroll=[self scrollForText:&rightText side:1]; self.leftText=leftText; self.rightText=rightText;
    self.leftScroll.frame=NSMakeRect(0,toolbarHeight,half-1,content.bounds.size.height-toolbarHeight); self.rightScroll.frame=NSMakeRect(half+1,toolbarHeight,half-1,content.bounds.size.height-toolbarHeight); self.leftScroll.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable; self.rightScroll.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable; [content addSubview:self.leftScroll]; [content addSubview:self.rightScroll];
    NSView *bar=[[NSView alloc] initWithFrame:NSMakeRect(0,0,content.bounds.size.width,toolbarHeight)]; bar.autoresizingMask=NSViewWidthSizable|NSViewMaxYMargin; [content addSubview:bar];
    self.mode=[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(18,22,130,26)]; self.mode.segmentCount=2; [self.mode setLabel:@"并排" forSegment:0]; [self.mode setLabel:@"统一" forSegment:1]; self.mode.trackingMode=NSSegmentSwitchTrackingSelectOne; self.mode.selectedSegment=0; self.mode.target=self; self.mode.action=@selector(changeFileCompareMode:); [bar addSubview:self.mode];
    NSButton *choose=[self button:@"重新选择" action:@selector(reselectFiles:)]; choose.frame=NSMakeRect(160,22,82,26); [bar addSubview:choose];
    self.previousButton=[self button:@"↑ 上一处" action:@selector(previousHunk:)]; self.previousButton.frame=NSMakeRect(content.bounds.size.width-240,22,78,26); self.previousButton.autoresizingMask=NSViewMinXMargin|NSViewMaxYMargin; [bar addSubview:self.previousButton];
    self.nextButton=[self button:@"↓ 下一处" action:@selector(nextHunk:)]; self.nextButton.frame=NSMakeRect(content.bounds.size.width-154,22,78,26); self.nextButton.autoresizingMask=NSViewMinXMargin|NSViewMaxYMargin; [bar addSubview:self.nextButton];
    self.position=[NSTextField labelWithString:@"0 / 0"]; self.position.alignment=NSTextAlignmentCenter; self.position.frame=NSMakeRect(content.bounds.size.width-70,26,58,18); self.position.autoresizingMask=NSViewMinXMargin|NSViewMaxYMargin; [bar addSubview:self.position]; [window center];
}
- (void)refreshDisplay {
    NSArray<TGDiffRow *> *displayRows=self.unified?self.rows:TGPairDiffRows(self.rows); [self.leftText presentRows:displayRows side:0 unified:self.unified]; [self.rightText presentRows:displayRows side:1 unified:NO];
    NSMutableArray *hunks=[NSMutableArray array]; NSUInteger changed=0; for(NSUInteger i=0;i<displayRows.count;i++){TGDiffRow *row=displayRows[i]; if(row.kind==TGDiffHunk)[hunks addObject:@(i)]; if(row.added||row.removed)changed++;} self.hunks=hunks; self.hunkIndex=hunks.count?0:-1;
    self.summary.stringValue=changed?[NSString stringWithFormat:@"%lu 行有变化 · UTF-8 · 改动块 %lu",(unsigned long)changed,(unsigned long)hunks.count]:@"两个文件内容一致"; self.previousButton.enabled=self.nextButton.enabled=hunks.count>0; [self updatePosition];
}
- (void)updatePosition { self.position.stringValue=[NSString stringWithFormat:@"%ld / %lu",(long)(self.hunks.count?self.hunkIndex+1:0),(unsigned long)self.hunks.count]; }
- (void)changeFileCompareMode:(id)sender { (void)sender; self.unified=self.mode.selectedSegment==1; [self refreshDisplay]; }
- (void)jumpToHunk:(NSInteger)index { if(!self.hunks.count)return; self.hunkIndex=(index+(NSInteger)self.hunks.count)%(NSInteger)self.hunks.count; CGFloat y=[self.hunks[self.hunkIndex] integerValue]*TGDiffRowHeight; [self.leftScroll.contentView scrollToPoint:NSMakePoint(0,y)]; [self.rightScroll.contentView scrollToPoint:NSMakePoint(0,y)]; [self.leftScroll reflectScrolledClipView:self.leftScroll.contentView]; [self.rightScroll reflectScrolledClipView:self.rightScroll.contentView]; [self updatePosition]; }
- (void)nextHunk:(id)sender { (void)sender; [self jumpToHunk:self.hunkIndex+1]; }
- (void)previousHunk:(id)sender { (void)sender; [self jumpToHunk:self.hunkIndex-1]; }
- (void)fileCompareScrolled:(NSNotification *)notification { if(self.syncing||notification.object!=self.leftScroll.contentView)return; self.syncing=YES; NSPoint point=self.rightScroll.contentView.bounds.origin; point.y=self.leftScroll.contentView.bounds.origin.y; [self.rightScroll.contentView scrollToPoint:point]; [self.rightScroll reflectScrolledClipView:self.rightScroll.contentView]; self.syncing=NO; }
- (void)reselectFiles:(id)sender { (void)sender; NSOpenPanel *panel=[NSOpenPanel openPanel]; panel.canChooseFiles=YES; panel.canChooseDirectories=NO; panel.allowsMultipleSelection=YES; panel.message=@"请选择两个要对比的文本或配置文件"; if([panel runModal]!=NSModalResponseOK||panel.URLs.count!=2)return; NSError *error=nil; TGFileCompareController *controller=[[TGFileCompareController alloc] initWithLeftPath:panel.URLs[0].path rightPath:panel.URLs[1].path error:&error]; if(!controller){[[NSAlert alertWithError:error] runModal];return;} [controller showWindow:nil]; [self close]; }
- (void)windowWillClose:(NSNotification *)notification { (void)notification; [[NSNotificationCenter defaultCenter] removeObserver:self]; }
@end

@implementation TGAppDelegate (StandaloneFileCompare)
- (void)compareTwoFiles:(id)sender { (void)sender; NSOpenPanel *panel=[NSOpenPanel openPanel]; panel.canChooseFiles=YES; panel.canChooseDirectories=NO; panel.allowsMultipleSelection=YES; panel.message=@"请选择两个要对比的文本或配置文件"; if([panel runModal]!=NSModalResponseOK)return; if(panel.URLs.count!=2){NSAlert *alert=[NSAlert new]; alert.messageText=@"需要选择两个文件"; alert.informativeText=@"请同时选择基准文件和修改后的文件。"; [alert addButtonWithTitle:@"知道了"]; [alert runModal]; return;} NSError *error=nil; TGFileCompareController *controller=[[TGFileCompareController alloc] initWithLeftPath:panel.URLs[0].path rightPath:panel.URLs[1].path error:&error]; if(!controller){[[NSAlert alertWithError:error] runModal];return;} [controller showWindow:nil]; [NSApp activateIgnoringOtherApps:YES]; }
@end
