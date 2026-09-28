#include "TGDiffPresentation.inc"

// Native read-only revision browser, with a shared row model for both diff modes.
@interface TGRevisionBrowser : NSWindowController <NSTableViewDataSource, NSTableViewDelegate, NSSplitViewDelegate, NSSearchFieldDelegate>
@property(nonatomic, strong) TGRepositoryService *service;
@property(nonatomic, copy) NSString *revision;
@property(nonatomic, copy) NSString *otherRevision;
@property(nonatomic, copy) NSString *revisionLabel;
@property(nonatomic, copy) NSString *otherLabel;
@property(nonatomic, copy) NSArray<NSDictionary *> *entries;
@property(nonatomic, copy) NSArray<NSDictionary *> *filteredEntries;
@property(nonatomic, strong) NSDictionary *selectedEntry;
@property(nonatomic, copy) NSString *patchText;
@property(nonatomic, copy) NSArray<TGDiffRow *> *patchRows;
@property(nonatomic, copy) NSArray<NSNumber *> *hunkRows;
@property(nonatomic) NSInteger hunkIndex;
@property(nonatomic) NSUInteger previewGeneration;
@property(nonatomic) BOOL syncingScroll;
@property(nonatomic) BOOL changingSelection;
@property(nonatomic, strong) TGDiffContainer *root;
@property(nonatomic, strong) NSSplitView *split;
@property(nonatomic, strong) TGDiffContainer *sidebar;
@property(nonatomic, strong) TGDiffContainer *detail;
@property(nonatomic, strong) NSTextField *titleLabel;
@property(nonatomic, strong) NSTextField *subtitleLabel;
@property(nonatomic, strong) NSTextField *summaryLabel;
@property(nonatomic, strong) NSTextField *totalsLabel;
@property(nonatomic, strong) NSTextField *fileCountLabel;
@property(nonatomic, strong) NSSearchField *fileSearch;
@property(nonatomic, strong) NSScrollView *fileScroll;
@property(nonatomic, strong) NSTableView *files;
@property(nonatomic, strong) NSTextField *fileTitle;
@property(nonatomic, strong) NSTextField *filePath;
@property(nonatomic, strong) NSTextField *fileStats;
@property(nonatomic, strong) NSSegmentedControl *mode;
@property(nonatomic, strong) NSButton *previousButton;
@property(nonatomic, strong) NSButton *nextButton;
@property(nonatomic, strong) NSButton *patchButton;
@property(nonatomic, strong) NSButton *pathButton;
@property(nonatomic, strong) NSTextField *changePosition;
@property(nonatomic, strong) NSTextField *leftHeading;
@property(nonatomic, strong) NSTextField *rightHeading;
@property(nonatomic, strong) NSTextField *footer;
@property(nonatomic, strong) NSTextField *emptyLabel;
@property(nonatomic, strong) TGDiffRuler *leftRuler;
@property(nonatomic, strong) TGDiffRuler *rightRuler;
@property(nonatomic, strong) NSScrollView *leftScroll;
@property(nonatomic, strong) NSScrollView *rightScroll;
@property(nonatomic, strong) TGDiffTextView *preview;
@property(nonatomic, strong) TGDiffTextView *rightPreview;
- (instancetype)initWithService:(TGRepositoryService *)service revision:(NSString *)revision other:(NSString *)other;
- (void)updateTitles;
@end

@implementation TGRevisionBrowser
- (instancetype)initWithService:(TGRepositoryService *)service revision:(NSString *)revision other:(NSString *)other {
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1280,820) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO;
    if(!(self=[super initWithWindow:window])) return nil;
    self.service=service;self.revision=revision;self.otherRevision=other;self.hunkIndex=-1;
    self.revisionLabel=[revision substringToIndex:MIN((NSUInteger)8,revision.length)];
    self.otherLabel=other.length?[other substringToIndex:MIN((NSUInteger)8,other.length)]:@"工作区";
    [self buildInterface];[self updateTitles];window.minSize=NSMakeSize(960,620);[window center];[self reloadFiles];return self;
}
- (NSButton *)button:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    NSButton *button=[NSButton buttonWithTitle:title target:self action:action];button.bezelStyle=NSBezelStyleRounded;
    if(symbol) {button.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];button.imagePosition=NSImageLeft;}
    button.font=[NSFont systemFontOfSize:11];return button;
}
- (NSScrollView *)codeScroll:(TGDiffTextView **)textView {
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,400,500)];scroll.hasVerticalScroller=YES;scroll.hasHorizontalScroller=YES;scroll.autohidesScrollers=YES;scroll.borderType=NSNoBorder;scroll.backgroundColor=NSColor.textBackgroundColor;
    TGDiffTextView *view=[[TGDiffTextView alloc] initWithFrame:scroll.contentView.bounds];scroll.documentView=view;

    scroll.contentView.postsBoundsChangedNotifications=YES;scroll.contentView.postsFrameChangedNotifications=YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(codeScrolled:) name:NSViewBoundsDidChangeNotification object:scroll.contentView];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(codeResized:) name:NSViewFrameDidChangeNotification object:scroll.contentView];
    *textView=view;return scroll;
}
- (void)buildInterface {
    self.root=[[TGDiffContainer alloc] initWithFrame:self.window.contentView.bounds];self.window.contentView=self.root;
    self.titleLabel=TGDiffLabel(self.otherRevision?@"分支代码比较":@"浏览版本文件",23,NSFontWeightSemibold);
    self.subtitleLabel=TGDiffLabel(@"",12,NSFontWeightRegular);self.subtitleLabel.textColor=NSColor.secondaryLabelColor;
    self.summaryLabel=TGDiffLabel(@"正在读取变更…",13,NSFontWeightMedium);self.summaryLabel.alignment=NSTextAlignmentRight;
    self.totalsLabel=TGDiffLabel(@"",12,NSFontWeightMedium);self.totalsLabel.alignment=NSTextAlignmentRight;
    for(NSView *v in @[self.titleLabel,self.subtitleLabel,self.summaryLabel,self.totalsLabel]) [self.root addSubview:v];
    self.split=[[NSSplitView alloc] initWithFrame:NSMakeRect(0,0,1280,724)];self.split.vertical=YES;self.split.dividerStyle=NSSplitViewDividerStyleThin;self.split.delegate=self;[self.root addSubview:self.split];
    self.sidebar=[[TGDiffContainer alloc] initWithFrame:NSMakeRect(0,0,310,724)];self.detail=[[TGDiffContainer alloc] initWithFrame:NSMakeRect(311,0,969,724)];[self.split addSubview:self.sidebar];[self.split addSubview:self.detail];
    self.fileCountLabel=TGDiffLabel(@"变更文件",12,NSFontWeightSemibold);[self.sidebar addSubview:self.fileCountLabel];
    self.fileSearch=[[NSSearchField alloc] initWithFrame:NSZeroRect];self.fileSearch.placeholderString=@"搜索文件名或路径";self.fileSearch.delegate=self;[self.sidebar addSubview:self.fileSearch];
    self.fileScroll=[[NSScrollView alloc] initWithFrame:NSZeroRect];self.fileScroll.hasVerticalScroller=YES;self.fileScroll.autohidesScrollers=YES;self.fileScroll.backgroundColor=NSColor.windowBackgroundColor;[self.sidebar addSubview:self.fileScroll];
    self.files=[[NSTableView alloc] initWithFrame:NSZeroRect];self.files.dataSource=self;self.files.delegate=self;self.files.rowHeight=54;self.files.intercellSpacing=NSMakeSize(0,2);self.files.headerView=nil;self.files.backgroundColor=NSColor.windowBackgroundColor;self.files.allowsEmptySelection=NO;
    NSTableColumn *column=[[NSTableColumn alloc] initWithIdentifier:@"path"];column.width=310;column.resizingMask=NSTableColumnAutoresizingMask;[self.files addTableColumn:column];self.fileScroll.documentView=self.files;
    self.fileTitle=TGDiffLabel(@"选择一个文件",17,NSFontWeightSemibold);self.filePath=TGDiffLabel(@"",11,NSFontWeightRegular);self.filePath.textColor=NSColor.secondaryLabelColor;self.fileStats=TGDiffLabel(@"",11,NSFontWeightMedium);self.fileStats.alignment=NSTextAlignmentRight;
    self.mode=[NSSegmentedControl segmentedControlWithLabels:@[@"并排对比",@"统一对比"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeMode:)];self.mode.selectedSegment=0;self.mode.segmentStyle=NSSegmentStyleRoundRect;self.mode.font=[NSFont systemFontOfSize:11];self.mode.hidden=!self.otherRevision;
    self.previousButton=[self button:@"" symbol:@"chevron.up" action:@selector(previousHunk:)];self.previousButton.toolTip=@"上一处改动";
    self.nextButton=[self button:@"" symbol:@"chevron.down" action:@selector(nextHunk:)];self.nextButton.toolTip=@"下一处改动";
    self.changePosition=TGDiffLabel(@"0 / 0",11,NSFontWeightRegular);self.changePosition.alignment=NSTextAlignmentCenter;self.changePosition.textColor=NSColor.secondaryLabelColor;
    self.patchButton=[self button:self.otherRevision?@"复制补丁":@"复制内容" symbol:@"doc.on.doc" action:@selector(copyPatch:)];
    self.pathButton=[self button:@"复制路径" symbol:nil action:@selector(copyPath:)];
    self.leftHeading=TGDiffLabel(@"",11,NSFontWeightMedium);self.rightHeading=TGDiffLabel(@"",11,NSFontWeightMedium);
    self.leftHeading.textColor=NSColor.secondaryLabelColor;self.rightHeading.textColor=NSColor.secondaryLabelColor;
    self.footer=TGDiffLabel(@"",11,NSFontWeightRegular);self.footer.textColor=NSColor.secondaryLabelColor;
    TGDiffTextView *left=nil,*right=nil;self.leftScroll=[self codeScroll:&left];self.preview=left;self.rightScroll=[self codeScroll:&right];self.rightPreview=right;
    self.leftRuler=[[TGDiffRuler alloc] initWithFrame:NSZeroRect];self.leftRuler.codeView=left;left.lineNumberView=self.leftRuler;
    self.rightRuler=[[TGDiffRuler alloc] initWithFrame:NSZeroRect];self.rightRuler.codeView=right;right.lineNumberView=self.rightRuler;
    for(NSView *v in @[self.fileTitle,self.filePath,self.fileStats,self.mode,self.previousButton,self.nextButton,self.changePosition,self.patchButton,self.pathButton,self.leftHeading,self.rightHeading,self.leftScroll,self.rightScroll,self.leftRuler,self.rightRuler,self.footer]) [self.detail addSubview:v];
    self.emptyLabel=TGDiffLabel(@"正在读取文件列表…",15,NSFontWeightRegular);self.emptyLabel.textColor=NSColor.secondaryLabelColor;self.emptyLabel.alignment=NSTextAlignmentCenter;[self.detail addSubview:self.emptyLabel];
    __weak TGRevisionBrowser *weakSelf=self;
    self.root.onResize=^{[weakSelf layoutInterface];};self.sidebar.onResize=^{[weakSelf layoutSidebar];};self.detail.onResize=^{[weakSelf layoutDetail];};
    [self layoutInterface];[self updateHunkControls];
}
- (void)updateTitles {
    self.window.title=self.otherRevision?[NSString stringWithFormat:@"比较 · %@ → %@",self.revisionLabel,self.otherLabel]:[@"版本文件 · " stringByAppendingString:self.revisionLabel];
    self.subtitleLabel.stringValue=[NSString stringWithFormat:@"%@   /   %@%@",self.service.repoPath.lastPathComponent,self.revisionLabel,self.otherRevision?[@"  →  " stringByAppendingString:self.otherLabel]:@""];self.subtitleLabel.toolTip=self.subtitleLabel.stringValue;
    self.leftHeading.stringValue=self.otherRevision?[NSString stringWithFormat:@"基准  ·  %@%@",self.revisionLabel,[self.revisionLabel isEqual:self.revision]?@"":[NSString stringWithFormat:@"  ·  %.8s",self.revision.UTF8String]]:self.revisionLabel;
    self.rightHeading.stringValue=[NSString stringWithFormat:@"目标  ·  %@%@",self.otherLabel,self.otherRevision.length && ![self.otherRevision isEqual:self.otherLabel]?[NSString stringWithFormat:@"  ·  %.8s",self.otherRevision.UTF8String]:@""];
    self.leftHeading.toolTip=self.leftHeading.stringValue;self.rightHeading.toolTip=self.rightHeading.stringValue;
}
- (void)layoutInterface {
    NSSize s=self.root.bounds.size;self.titleLabel.frame=NSMakeRect(24,s.height-46,MAX(100,s.width-330),29);self.subtitleLabel.frame=NSMakeRect(24,s.height-73,MAX(100,s.width-330),19);
    self.summaryLabel.frame=NSMakeRect(s.width-280,s.height-44,256,21);self.totalsLabel.frame=NSMakeRect(s.width-280,s.height-69,256,19);
    self.split.frame=NSMakeRect(0,0,s.width,MAX(100,s.height-94));[self layoutSidebar];[self layoutDetail];
}
- (void)layoutSidebar {
    NSSize s=self.sidebar.bounds.size;self.fileCountLabel.frame=NSMakeRect(16,s.height-28,s.width-32,18);self.fileSearch.frame=NSMakeRect(12,s.height-66,s.width-24,28);
    self.fileScroll.frame=NSMakeRect(6,8,MAX(100,s.width-12),MAX(0,s.height-84));self.files.tableColumns.firstObject.width=self.fileScroll.contentSize.width;
}
- (BOOL)isSideBySide {return self.otherRevision!=nil && self.mode.selectedSegment==0;}
- (void)layoutDetail {
    NSSize s=self.detail.bounds.size;CGFloat codeTop=s.height-144,codeHeight=MAX(50,codeTop-29);
    self.fileTitle.frame=NSMakeRect(20,s.height-35,MAX(120,s.width-160),23);self.filePath.frame=NSMakeRect(20,s.height-57,MAX(120,s.width-40),17);self.fileStats.frame=NSMakeRect(s.width-138,s.height-31,118,18);
    self.mode.frame=NSMakeRect(18,s.height-102,170,28);
    self.previousButton.frame=NSMakeRect(200,s.height-100,28,26);self.nextButton.frame=NSMakeRect(230,s.height-100,28,26);self.changePosition.frame=NSMakeRect(264,s.height-95,54,18);
    self.patchButton.frame=NSMakeRect(s.width-204,s.height-100,98,26);self.pathButton.frame=NSMakeRect(s.width-102,s.height-100,86,26);
    self.previousButton.hidden=self.nextButton.hidden=self.changePosition.hidden=!self.otherRevision;
    CGFloat half=self.isSideBySide?floor((s.width-1)/2):s.width;
    CGFloat gutter=self.otherRevision && !self.isSideBySide?90:56;
    self.leftRuler.frame=NSMakeRect(0,29,gutter,codeHeight);self.leftScroll.frame=NSMakeRect(gutter,29,MAX(1,half-gutter),codeHeight);
    self.rightRuler.frame=NSMakeRect(half+1,29,56,codeHeight);self.rightScroll.frame=NSMakeRect(half+57,29,MAX(1,s.width-half-57),codeHeight);self.rightScroll.hidden=self.rightRuler.hidden=self.rightHeading.hidden=!self.isSideBySide;
    self.leftHeading.frame=NSMakeRect(16,codeTop+6,MAX(50,half-32),18);self.rightHeading.frame=NSMakeRect(half+16,codeTop+6,MAX(50,half-32),18);
    self.footer.frame=NSMakeRect(18,6,MAX(80,s.width-36),17);self.emptyLabel.frame=NSMakeRect(28,MAX(40,codeTop/2),MAX(100,s.width-56),24);
    [self.preview fitDocument];[self.rightPreview fitDocument];
}
- (CGFloat)splitView:(NSSplitView *)split constrainMinCoordinate:(CGFloat)value ofSubviewAt:(NSInteger)index {(void)split;(void)value;(void)index;return 240;}
- (CGFloat)splitView:(NSSplitView *)split constrainMaxCoordinate:(CGFloat)value ofSubviewAt:(NSInteger)index {(void)value;(void)index;return MIN(420,split.bounds.size.width-620);}
- (void)splitView:(NSSplitView *)split resizeSubviewsWithOldSize:(NSSize)oldSize {
    (void)oldSize;CGFloat width=MAX(240,MIN(self.sidebar.frame.size.width?:310,split.bounds.size.width-620));self.sidebar.frame=NSMakeRect(0,0,width,split.bounds.size.height);self.detail.frame=NSMakeRect(width+split.dividerThickness,0,split.bounds.size.width-width-split.dividerThickness,split.bounds.size.height);
}
- (NSArray *)diffArguments {
    NSMutableArray *args=[NSMutableArray arrayWithArray:@[@"diff",@"--no-ext-diff",@"--no-textconv",@"--no-color",@"--no-renames",self.revision]];
    if(self.otherRevision.length) [args addObject:self.otherRevision];return args;
}
- (void)reloadFiles {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSError *error=nil;NSMutableArray *args=self.otherRevision?[[self diffArguments] mutableCopy]:[NSMutableArray arrayWithArray:@[@"ls-tree",@"-r",@"-z",@"--long",self.revision]];
        if(self.otherRevision) [args addObjectsFromArray:@[@"--name-status",@"-z",@"--"]];
        NSString *output=[self.service runGit:args error:&error];NSMutableArray<NSMutableDictionary *> *rows=[NSMutableArray array];NSArray *records=[output componentsSeparatedByString:@"\0"];
        for(NSUInteger i=0;i<records.count;i++) {
            NSString *record=records[i];if(!record.length) continue;
            if(self.otherRevision) {if(i+1>=records.count) break;[rows addObject:[@{@"status":record,@"path":records[++i]} mutableCopy]];}
            else {
                NSRange tab=[record rangeOfString:@"\t"];if(tab.location==NSNotFound) continue;
                NSArray *meta=[[[record substringToIndex:tab.location] componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];if(meta.count<4) continue;
                [rows addObject:[@{@"path":[record substringFromIndex:tab.location+1],@"type":meta[1],@"oid":meta[2],@"size":meta[3]} mutableCopy]];
            }
        }
        NSInteger added=0,removed=0,binary=0;BOOL statsAvailable=YES;
        if(self.otherRevision && !error) {
            NSMutableArray *statsArgs=[[self diffArguments] mutableCopy];[statsArgs addObjectsFromArray:@[@"--numstat",@"-z",@"--"]];NSError *statsError=nil;NSString *stats=[self.service runGit:statsArgs error:&statsError];statsAvailable=stats!=nil;
            NSMutableDictionary *byPath=[NSMutableDictionary dictionary];for(NSMutableDictionary *entry in rows) byPath[entry[@"path"]]=entry;
            for(NSString *record in [stats componentsSeparatedByString:@"\0"]) {
                NSRange a=[record rangeOfString:@"\t"];if(a.location==NSNotFound) continue;NSRange b=[record rangeOfString:@"\t" options:0 range:NSMakeRange(a.location+1,record.length-a.location-1)];if(b.location==NSNotFound) continue;
                NSMutableDictionary *entry=byPath[[record substringFromIndex:b.location+1]];if(!entry) continue;
                NSString *plus=[record substringToIndex:a.location],*minus=[record substringWithRange:NSMakeRange(a.location+1,b.location-a.location-1)];
                entry[@"binary"]=@([plus isEqual:@"-"]);if([entry[@"binary"] boolValue]) binary++;
                else {entry[@"added"]=@(plus.integerValue);entry[@"removed"]=@(minus.integerValue);added+=plus.integerValue;removed+=minus.integerValue;}
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{
            self.entries=rows;self.summaryLabel.stringValue=error?@"读取失败":[NSString stringWithFormat:@"%lu 个%@文件",(unsigned long)rows.count,self.otherRevision?@"变更":@""];
            if(self.otherRevision && !error && statsAvailable) [self setStats:self.totalsLabel added:added removed:removed suffix:binary?[NSString stringWithFormat:@"  · %ld 个二进制文件",(long)binary]:statsAvailable?@"":@"  · 统计不可用"];
            if(self.otherRevision && !statsAvailable && !error) self.totalsLabel.stringValue=@"行数统计暂不可用";
            if(error) {self.filteredEntries=@[];[self.files reloadData];[self showMessage:error.localizedDescription];}else [self filterFiles];
        });
    });
}
- (void)setStats:(NSTextField *)label added:(NSInteger)added removed:(NSInteger)removed suffix:(NSString *)suffix {
    NSMutableParagraphStyle *alignment=[NSMutableParagraphStyle new];alignment.alignment=label.alignment;
    NSString *text=[NSString stringWithFormat:@"+%ld   −%ld%@",(long)added,(long)removed,suffix];NSMutableAttributedString *s=[[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.secondaryLabelColor,NSParagraphStyleAttributeName:alignment}];
    [s addAttribute:NSForegroundColorAttributeName value:TGDiffGreen() range:[text rangeOfString:[NSString stringWithFormat:@"+%ld",(long)added]]];[s addAttribute:NSForegroundColorAttributeName value:TGDiffRed() range:[text rangeOfString:[NSString stringWithFormat:@"−%ld",(long)removed]]];label.attributedStringValue=s;
}
- (void)controlTextDidChange:(NSNotification *)notification {if(notification.object==self.fileSearch) [self filterFiles];}
- (void)filterFiles {
    NSString *query=self.fileSearch.stringValue,*path=self.selectedEntry[@"path"];
    self.filteredEntries=[self.entries filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *entry,NSDictionary *unused){(void)unused;return !query.length || [entry[@"path"] rangeOfString:query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound;}]];
    self.fileCountLabel.stringValue=[NSString stringWithFormat:@"%@文件   %lu / %lu",self.otherRevision?@"变更":@"",(unsigned long)self.filteredEntries.count,(unsigned long)self.entries.count];
    self.changingSelection=YES;[self.files reloadData];NSUInteger selected=[self.filteredEntries indexOfObjectPassingTest:^BOOL(NSDictionary *entry,NSUInteger i,BOOL *stop){(void)i;(void)stop;return [entry[@"path"] isEqual:path];}];
    if(self.filteredEntries.count) [self.files selectRowIndexes:[NSIndexSet indexSetWithIndex:selected==NSNotFound?0:selected] byExtendingSelection:NO];else [self.files deselectAll:nil];
    self.changingSelection=NO;
    if(self.filteredEntries.count) [self loadSelectedFile];else {self.previewGeneration++;self.selectedEntry=nil;self.fileTitle.stringValue=@"没有可显示的文件";self.filePath.stringValue=@"";self.fileStats.stringValue=@"";[self showMessage:query.length?@"没有匹配的文件，请调整搜索内容。":self.otherRevision?@"两个版本之间没有文件差异。":@"这个版本没有文件。"];}
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table {(void)table;return self.filteredEntries.count;}
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    (void)column;TGDiffFileCell *cell=[table makeViewWithIdentifier:@"file" owner:self];
    if(!cell) {
        cell=[[TGDiffFileCell alloc] initWithFrame:NSMakeRect(0,0,table.bounds.size.width,54)];cell.identifier=@"file";
        cell.statusLabel=TGDiffLabel(@"",11,NSFontWeightBold);cell.statusLabel.frame=NSMakeRect(8,19,22,18);cell.statusLabel.alignment=NSTextAlignmentCenter;
        cell.textField=TGDiffLabel(@"",12,NSFontWeightMedium);cell.textField.frame=NSMakeRect(36,28,cell.bounds.size.width-106,19);cell.textField.autoresizingMask=NSViewWidthSizable;
        cell.pathLabel=TGDiffLabel(@"",10,NSFontWeightRegular);cell.pathLabel.frame=NSMakeRect(36,9,cell.bounds.size.width-46,17);cell.pathLabel.autoresizingMask=NSViewWidthSizable;
        cell.statsLabel=TGDiffLabel(@"",10,NSFontWeightRegular);cell.statsLabel.frame=NSMakeRect(cell.bounds.size.width-65,29,57,16);cell.statsLabel.autoresizingMask=NSViewMinXMargin;cell.statsLabel.alignment=NSTextAlignmentRight;
        for(NSView *v in @[cell.statusLabel,cell.textField,cell.pathLabel,cell.statsLabel]) [cell addSubview:v];
    }
    NSDictionary *entry=self.filteredEntries[row];NSString *path=entry[@"path"];cell.status=entry[@"status"]?:@"";cell.statusLabel.stringValue=cell.status.length?cell.status:@"·";cell.textField.stringValue=path.lastPathComponent;cell.pathLabel.stringValue=[path stringByDeletingLastPathComponent].length?[path stringByDeletingLastPathComponent]:@"根目录";
    cell.statsLabel.stringValue=[entry[@"binary"] boolValue]?@"二进制":entry[@"added"]?[NSString stringWithFormat:@"+%@ −%@",entry[@"added"],entry[@"removed"]]:@"";cell.toolTip=path;cell.statsLabel.toolTip=cell.statsLabel.stringValue;[cell resizeSubviewsWithOldSize:cell.bounds.size];[cell setBackgroundStyle:cell.backgroundStyle];return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {(void)notification;if(!self.changingSelection) [self loadSelectedFile];}
- (void)showMessage:(NSString *)message {
    self.patchText=nil;self.patchRows=@[];self.hunkRows=@[];self.hunkIndex=-1;self.mode.enabled=NO;self.patchButton.enabled=NO;self.pathButton.enabled=self.selectedEntry!=nil;self.emptyLabel.stringValue=message;self.emptyLabel.toolTip=message;self.emptyLabel.hidden=NO;
    [self.preview presentRows:@[] side:0 unified:NO];[self.rightPreview presentRows:@[] side:1 unified:NO];[self updateHunkControls];self.footer.stringValue=@"";
}
- (void)loadSelectedFile {
    NSInteger row=self.files.selectedRow;if(row<0 || row>=(NSInteger)self.filteredEntries.count) return;
    NSDictionary *entry=self.filteredEntries[row];self.selectedEntry=entry;NSUInteger generation=++self.previewGeneration;self.fileTitle.stringValue=[entry[@"path"] lastPathComponent];self.fileTitle.toolTip=entry[@"path"];self.filePath.stringValue=entry[@"path"];self.filePath.toolTip=entry[@"path"];
    if(entry[@"added"]) [self setStats:self.fileStats added:[entry[@"added"] integerValue] removed:[entry[@"removed"] integerValue] suffix:@""];else self.fileStats.stringValue=[entry[@"binary"] boolValue]?@"二进制文件":@"";
    [self showMessage:@"正在加载内容…"];
    if(self.otherRevision && [entry[@"binary"] boolValue]) {[self showMessage:@"二进制文件发生变化，无法显示文本差异。"];return;}
    if(!self.otherRevision && ![entry[@"type"] isEqual:@"blob"]) {[self showMessage:[NSString stringWithFormat:@"子模块指针：%@",entry[@"oid"]]];return;}
    if(!self.otherRevision && [entry[@"size"] longLongValue]>2*1024*1024) {[self showMessage:@"文件超过 2 MB，未加载文本预览。"];return;}
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSError *error=nil;NSMutableArray *args=self.otherRevision?[[self diffArguments] mutableCopy]:[NSMutableArray arrayWithArray:@[@"cat-file",@"blob",entry[@"oid"]]];
        if(self.otherRevision) [args addObjectsFromArray:@[@"--unified=3",@"--",[@":(literal)" stringByAppendingString:entry[@"path"]]]];
        NSString *text=[self.service runGit:args error:&error];NSString *message=error.localizedDescription;
        if(!message && !self.otherRevision && ((!text.length && [entry[@"size"] integerValue]>0) || [text rangeOfString:@"\0"].location!=NSNotFound)) message=@"二进制文件或非 UTF-8 文本，未显示文本预览。";
        if(text.length>2*1024*1024) message=@"差异超过 2 MB，未加载文本预览。";
        NSArray *rows=message?@[]:self.otherRevision?TGParseDiff(text):@[];
        dispatch_async(dispatch_get_main_queue(),^{
            if(generation!=self.previewGeneration) return;
            if(message) {[self showMessage:message];return;}
            self.patchText=text?:@"";self.patchRows=rows;self.mode.enabled=self.otherRevision!=nil;self.patchButton.enabled=YES;self.pathButton.enabled=YES;self.emptyLabel.hidden=YES;self.hunkIndex=-1;
            if(self.otherRevision) {
                if(!rows.count) {[self showMessage:text.length?@"文件属性发生变化，没有可显示的文本改动。":@"这个文件没有文本差异。"];return;}
                [self displayDiff];
            } else {
                NSMutableArray *fileRows=[NSMutableArray array];NSArray *lines=[text componentsSeparatedByString:@"\n"];NSUInteger count=lines.count;if([text hasSuffix:@"\n"] || !text.length) count--;
                for(NSUInteger i=0;i<count;i++) {TGDiffRow *r=[TGDiffRow new];r.oldText=r.updatedText=lines[i];r.oldNumber=r.newNumber=i+1;[fileRows addObject:r];}
                [self.preview presentRows:fileRows side:0 unified:NO];self.footer.stringValue=[NSString stringWithFormat:@"%lu 行  ·  UTF-8  ·  ⌘F 查找内容",(unsigned long)count];
            }
        });
    });
}
- (void)displayDiff {
    NSArray *rows=self.isSideBySide?TGPairDiffRows(self.patchRows):self.patchRows;BOOL unified=!self.isSideBySide;
    self.syncingScroll=YES;[self.preview presentRows:rows side:0 unified:unified];[self.rightPreview presentRows:rows side:1 unified:NO];self.syncingScroll=NO;
    NSMutableArray *hunks=[NSMutableArray array];for(NSUInteger i=0;i<rows.count;i++) if(((TGDiffRow *)rows[i]).kind==TGDiffHunk) [hunks addObject:@(i)];self.hunkRows=hunks;
    self.footer.stringValue=[NSString stringWithFormat:@"%lu 处改动  ·  上下文 3 行  ·  ⌘F 查找内容",(unsigned long)hunks.count];[self layoutDetail];
    for(NSScrollView *scroll in @[self.leftScroll,self.rightScroll]) {[scroll.contentView scrollToPoint:NSMakePoint(-scroll.contentInsets.left,-scroll.contentInsets.top)];[scroll reflectScrolledClipView:scroll.contentView];}
    [self updateHunkControls];
}
- (void)changeMode:(id)sender {(void)sender;NSInteger hunk=MAX(0,self.hunkIndex);[self displayDiff];[self jumpToHunk:MIN(hunk,(NSInteger)self.hunkRows.count-1)];}
- (void)updateHunkControls {
    self.previousButton.enabled=self.nextButton.enabled=self.hunkRows.count>0;self.changePosition.stringValue=[NSString stringWithFormat:@"%ld / %lu",(long)(self.hunkRows.count?MAX(0,self.hunkIndex)+1:0),(unsigned long)self.hunkRows.count];
}
- (void)jumpToHunk:(NSInteger)index {
    if(!self.hunkRows.count) return;self.hunkIndex=MAX(0,MIN(index,(NSInteger)self.hunkRows.count-1));NSPoint p=self.leftScroll.contentView.bounds.origin;p.y=[self.hunkRows[self.hunkIndex] integerValue]*TGDiffRowHeight;
    [self.preview scrollPoint:p];self.hunkIndex=MAX(0,MIN(index,(NSInteger)self.hunkRows.count-1));[self updateHunkControls];
}
- (void)nextHunk:(id)sender {(void)sender;[self jumpToHunk:(MAX(0,self.hunkIndex)+1)%(NSInteger)MAX(1,self.hunkRows.count)];}
- (void)previousHunk:(id)sender {(void)sender;[self jumpToHunk:(MAX(0,self.hunkIndex)+(NSInteger)self.hunkRows.count-1)%(NSInteger)MAX(1,self.hunkRows.count)];}
- (void)codeResized:(NSNotification *)notification {(void)notification;if(!self.syncingScroll){self.syncingScroll=YES;[self.preview fitDocument];[self.rightPreview fitDocument];self.syncingScroll=NO;}}
- (void)codeScrolled:(NSNotification *)notification {
    if(self.syncingScroll || (notification.object==self.rightScroll.contentView && !self.isSideBySide)) return;self.syncingScroll=YES;NSClipView *source=notification.object;NSScrollView *other=source==self.leftScroll.contentView?self.rightScroll:self.leftScroll;
    if(self.isSideBySide) {NSPoint p=other.contentView.bounds.origin;p.y=source.bounds.origin.y;[other.contentView scrollToPoint:p];[other reflectScrolledClipView:other.contentView];}
    [self.leftRuler setNeedsDisplay:YES];[self.rightRuler setNeedsDisplay:YES];
    NSInteger current=0;for(NSUInteger i=0;i<self.hunkRows.count;i++) if([self.hunkRows[i] integerValue]*TGDiffRowHeight<=source.bounds.origin.y+TGDiffRowHeight) current=i;
    if(self.hunkRows.count) self.hunkIndex=current;[self updateHunkControls];self.syncingScroll=NO;
}
- (void)findCode:(BOOL)next {
    TGDiffTextView *view=self.window.firstResponder==self.rightPreview && self.isSideBySide?self.rightPreview:self.preview;
    [self.window makeFirstResponder:view];NSMenuItem *action=[NSMenuItem new];action.tag=next?NSTextFinderActionNextMatch:NSTextFinderActionShowFindInterface;[view performTextFinderAction:action];
}
- (void)copyPatch:(id)sender {(void)sender;if(self.patchText) {[NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:self.patchText forType:NSPasteboardTypeString];self.footer.stringValue=self.otherRevision?@"已复制完整文件补丁":@"已复制文件内容";}}
- (void)copyPath:(id)sender {(void)sender;NSString *path=self.selectedEntry[@"path"];if(path){[NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:path forType:NSPasteboardTypeString];self.footer.stringValue=@"已复制相对路径";}}
@end
