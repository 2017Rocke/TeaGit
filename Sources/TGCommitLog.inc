// Native history browser. Git fields are NUL-delimited; message text is never
// parsed as lines or rendered as markup. Paging stays anchored to a commit OID.
static const NSUInteger TGLogPageSize = 200;

static NSArray<NSDictionary *> *TGParseCommitLog(NSString *text, NSError **error) {
    if (!text.length) return @[];
    NSMutableArray<NSString *> *fields = [[text componentsSeparatedByString:@"\0"] mutableCopy];
    if ([fields.lastObject isEqual:@""]) [fields removeLastObject];
    if (fields.count % 11) {
        if (error) *error = [NSError errorWithDomain:@"TeaGit.Log" code:1 userInfo:@{NSLocalizedDescriptionKey:@"提交日志格式不完整，请重试。"}];
        return nil;
    }
    NSArray *keys = @[@"oid", @"parents", @"author", @"email", @"authorDate", @"committer", @"committerEmail", @"commitDate", @"refs", @"subject", @"message"];
    NSMutableArray *entries = [NSMutableArray array];
    NSCharacterSet *invalidOID = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
    for (NSUInteger i = 0; i < fields.count; i += keys.count) {
        NSString *oid = fields[i];
        if ((oid.length != 40 && oid.length != 64) || [oid rangeOfCharacterFromSet:invalidOID].location != NSNotFound) {
            if (error) *error = [NSError errorWithDomain:@"TeaGit.Log" code:2 userInfo:@{NSLocalizedDescriptionKey:@"无法识别提交 ID，请重试。"}];
            return nil;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        for (NSUInteger k = 0; k < keys.count; k++) entry[keys[k]] = fields[i+k];
        [entries addObject:entry];
    }
    return entries;
}

static NSArray<NSString *> *TGCommitLogArguments(NSString *oid, NSUInteger offset) {
    return @[@"log", @"-z", @"--no-color", @"--no-show-signature", @"--no-notes", @"--encoding=UTF-8", @"--topo-order", @"--decorate=short",
             [NSString stringWithFormat:@"--max-count=%lu", (unsigned long)TGLogPageSize+1],
             [NSString stringWithFormat:@"--skip=%lu", (unsigned long)offset],
             @"--format=%H%x00%P%x00%an%x00%ae%x00%aI%x00%cn%x00%ce%x00%cI%x00%D%x00%s%x00%B", oid, @"--"];
}

static NSString *TGLogShortOID(NSString *oid) { return [oid substringToIndex:MIN(oid.length, (NSUInteger)8)]; }
static NSString *TGLogDate(NSString *date) {
    // Preserve the recorded time zone instead of silently changing its meaning.
    return [date stringByReplacingOccurrencesOfString:@"T" withString:@" "];
}

@interface TGLogSurface : TGDiffContainer
@property(nonatomic) BOOL detailSurface;
@end
@implementation TGLogSurface
- (void)drawRect:(NSRect)dirty {
    (void)dirty; [(self.detailSurface ? NSColor.textBackgroundColor : NSColor.windowBackgroundColor) setFill]; NSRectFill(self.bounds);
}
@end

@interface TGLogCell : NSTableCellView
@property(nonatomic, strong) NSTextField *metadata;
@property(nonatomic, strong) NSTextField *stamp;
@property(nonatomic, strong) NSTextField *hashLabel;
@end
@implementation TGLogCell
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.textField = TGDiffLabel(@"", 13, NSFontWeightSemibold);
    self.textField.lineBreakMode = NSLineBreakByTruncatingTail;
    self.metadata = TGDiffLabel(@"", 11, NSFontWeightRegular);
    self.metadata.lineBreakMode = NSLineBreakByTruncatingTail;
    self.stamp = TGDiffLabel(@"", 10, NSFontWeightRegular); self.stamp.alignment = NSTextAlignmentRight;
    self.hashLabel = TGDiffLabel(@"", 10, NSFontWeightRegular);
    self.hashLabel.font = [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightRegular];
    for (NSView *view in @[self.textField, self.metadata, self.stamp, self.hashLabel]) [self addSubview:view];
    return self;
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize]; CGFloat w = self.bounds.size.width;
    self.textField.frame = NSMakeRect(12, 47, MAX(40,w-24), 19);
    self.metadata.frame = NSMakeRect(12, 26, MAX(40,w-24), 16);
    self.hashLabel.frame = NSMakeRect(12, 7, 86, 15);
    self.stamp.frame = NSMakeRect(104, 7, MAX(40,w-116), 15);
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style]; BOOL selected = style == NSBackgroundStyleEmphasized;
    self.textField.textColor = selected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
    self.metadata.textColor = self.stamp.textColor = self.hashLabel.textColor = selected ? NSColor.alternateSelectedControlTextColor : NSColor.secondaryLabelColor;
}
@end

@interface TGLogRow : NSTableRowView
@end
@implementation TGLogRow
- (NSBackgroundStyle)interiorBackgroundStyle { return NSBackgroundStyleNormal; }
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [TGDiffColor(@"TeaGit.Log.Selection",0xe4efe9,0x2d4037) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,2,2) xRadius:8 yRadius:8] fill];
}
@end

@interface TGCommitLogBrowser : NSWindowController <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSSplitViewDelegate>
@property(nonatomic, strong) TGRepositoryService *service;
@property(nonatomic, copy) NSString *revision;
@property(nonatomic, copy) NSArray<NSDictionary *> *entries;
@property(nonatomic, copy) NSArray<NSDictionary *> *filteredEntries;
@property(nonatomic, strong) NSDictionary *selectedEntry;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL hasMore;
@property(nonatomic) BOOL closed;
@property(nonatomic) BOOL changingSelection;
@property(nonatomic) NSUInteger generation;
@property(nonatomic, copy) NSString *loadError;
@property(nonatomic, strong) TGLogSurface *root;
@property(nonatomic, strong) TGLogSurface *sidebar;
@property(nonatomic, strong) TGLogSurface *detail;
@property(nonatomic, strong) NSSplitView *split;
@property(nonatomic, strong) NSTextField *heading;
@property(nonatomic, strong) NSTextField *context;
@property(nonatomic, strong) NSSearchField *search;
@property(nonatomic, strong) NSTextField *countLabel;
@property(nonatomic, strong) NSTextField *listEmpty;
@property(nonatomic, strong) NSScrollView *listScroll;
@property(nonatomic, strong) NSTableView *table;
@property(nonatomic, strong) NSButton *loadButton;
@property(nonatomic, strong) NSTextField *footer;
@property(nonatomic, strong) NSProgressIndicator *spinner;
@property(nonatomic, strong) NSTextField *detailKind;
@property(nonatomic, strong) NSScrollView *detailScroll;
@property(nonatomic, strong) NSTextView *detailText;
@property(nonatomic, strong) NSButton *idButton;
@property(nonatomic, strong) NSButton *messageButton;
- (instancetype)initWithService:(TGRepositoryService *)service revision:(NSString *)revision label:(NSString *)label;
- (void)loadNextPage:(id)sender;
- (void)filterEntries;
@end

@implementation TGCommitLogBrowser
- (instancetype)initWithService:(TGRepositoryService *)service revision:(NSString *)revision label:(NSString *)label {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1120,740)
                                                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
                                                  backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO; window.minSize = NSMakeSize(900,560);
    window.title = [NSString stringWithFormat:@"提交日志 · %@", service.repoPath.lastPathComponent];
    if (!(self = [super initWithWindow:window])) return nil;
    self.service = service; self.revision = revision; self.entries = @[]; self.filteredEntries = @[]; self.hasMore = YES;
    [self buildInterface];
    self.context.stringValue = [NSString stringWithFormat:@"%@   /   %@   ·   从此提交向前查看历史", service.repoPath.lastPathComponent, label.length ? label : TGLogShortOID(revision)];
    self.context.toolTip = self.context.stringValue;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(windowClosing:) name:NSWindowWillCloseNotification object:window];
    [window center]; [self loadNextPage:nil]; return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)windowClosing:(NSNotification *)notification { (void)notification; self.closed = YES; self.generation++; }
- (NSButton *)button:(NSString *)title action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action]; button.bezelStyle = NSBezelStyleRounded; button.font = [NSFont systemFontOfSize:12]; return button;
}
- (void)buildInterface {
    self.root = [[TGLogSurface alloc] initWithFrame:self.window.contentView.bounds]; self.window.contentView = self.root;
    self.heading = TGDiffLabel(@"提交日志", 24, NSFontWeightBold);
    self.context = TGDiffLabel(@"", 12, NSFontWeightRegular); self.context.textColor = NSColor.secondaryLabelColor;
    self.search = [[NSSearchField alloc] initWithFrame:NSZeroRect]; self.search.placeholderString = @"搜索已加载的提交、作者或 ID"; self.search.delegate = self;
    self.search.sendsSearchStringImmediately = YES; self.search.accessibilityLabel = @"搜索已加载的提交";
    self.split = [[NSSplitView alloc] initWithFrame:NSZeroRect]; self.split.vertical = YES; self.split.dividerStyle = NSSplitViewDividerStyleThin; self.split.delegate = self;
    self.sidebar = [[TGLogSurface alloc] initWithFrame:NSMakeRect(0,0,400,646)];
    self.detail = [[TGLogSurface alloc] initWithFrame:NSMakeRect(401,0,719,646)]; self.detail.detailSurface = YES;
    [self.split addSubview:self.sidebar]; [self.split addSubview:self.detail];
    for (NSView *view in @[self.heading,self.context,self.search,self.split]) [self.root addSubview:view];
    self.countLabel = TGDiffLabel(@"正在读取提交…", 11, NSFontWeightMedium); self.countLabel.textColor = NSColor.secondaryLabelColor;
    self.listScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect]; self.listScroll.hasVerticalScroller = YES; self.listScroll.autohidesScrollers = YES; self.listScroll.drawsBackground = NO;
    self.table = [[NSTableView alloc] initWithFrame:NSZeroRect]; self.table.dataSource = self; self.table.delegate = self;
    self.table.headerView = nil; self.table.rowHeight = 78; self.table.intercellSpacing = NSMakeSize(0,4);
    self.table.autoresizingMask = NSViewWidthSizable;
    self.table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    self.table.style = NSTableViewStyleFullWidth; self.table.selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
    self.table.backgroundColor = NSColor.windowBackgroundColor; self.table.allowsEmptySelection = NO;
    self.table.accessibilityLabel = @"提交列表";
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"commit"]; column.resizingMask = NSTableColumnAutoresizingMask; [self.table addTableColumn:column]; self.listScroll.documentView = self.table;
    self.listEmpty = TGDiffLabel(@"正在加载…", 13, NSFontWeightRegular); self.listEmpty.textColor = NSColor.secondaryLabelColor; self.listEmpty.alignment = NSTextAlignmentCenter;
    self.loadButton = [self button:@"加载更早的提交" action:@selector(loadNextPage:)];
    self.footer = TGDiffLabel(@"", 11, NSFontWeightRegular); self.footer.textColor = NSColor.secondaryLabelColor; self.footer.alignment = NSTextAlignmentCenter;
    self.spinner = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect]; self.spinner.style = NSProgressIndicatorStyleSpinning; self.spinner.controlSize = NSControlSizeSmall; self.spinner.displayedWhenStopped = NO;
    for (NSView *view in @[self.countLabel,self.listScroll,self.listEmpty,self.loadButton,self.footer,self.spinner]) [self.sidebar addSubview:view];
    self.detailKind = TGDiffLabel(@"提交详情", 11, NSFontWeightSemibold); self.detailKind.textColor = NSColor.secondaryLabelColor;
    self.idButton = [self button:@"复制提交 ID" action:@selector(copyCommitID:)];
    self.messageButton = [self button:@"复制说明" action:@selector(copyCommitMessage:)];
    self.detailScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect]; self.detailScroll.hasVerticalScroller = YES; self.detailScroll.autohidesScrollers = YES; self.detailScroll.borderType = NSNoBorder;
    self.detailText = [[NSTextView alloc] initWithFrame:NSMakeRect(0,0,660,500)]; self.detailText.editable = NO; self.detailText.selectable = YES; self.detailText.richText = YES;
    self.detailText.backgroundColor = NSColor.textBackgroundColor; self.detailText.textContainerInset = NSMakeSize(24,20);
    self.detailText.verticallyResizable = YES; self.detailText.horizontallyResizable = NO;
    self.detailText.autoresizingMask = NSViewWidthSizable; self.detailText.minSize = NSMakeSize(0,0); self.detailText.maxSize = NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
    self.detailText.textContainer.widthTracksTextView = YES; self.detailText.textContainer.containerSize = NSMakeSize(660,CGFLOAT_MAX);
    self.detailText.usesFindBar = YES; self.detailText.accessibilityLabel = @"提交详情和完整说明"; self.detailScroll.documentView = self.detailText;
    for (NSView *view in @[self.detailKind,self.idButton,self.messageButton,self.detailScroll]) [self.detail addSubview:view];
    __weak TGCommitLogBrowser *weakSelf = self;
    self.root.onResize = ^{ [weakSelf layoutInterface]; };
    self.sidebar.onResize = ^{ [weakSelf layoutSidebar]; };
    self.detail.onResize = ^{ [weakSelf layoutDetail]; };
    [self layoutInterface]; [self displaySelection];
}
- (void)layoutInterface {
    NSSize s = self.root.bounds.size;
    self.heading.frame = NSMakeRect(24,s.height-43,250,31);
    self.context.frame = NSMakeRect(24,s.height-70,MAX(50,s.width-380),19);
    self.search.frame = NSMakeRect(s.width-336,s.height-60,312,30);
    self.split.frame = NSMakeRect(0,0,s.width,MAX(150,s.height-92));
    [self.split adjustSubviews]; [self layoutSidebar]; [self layoutDetail];
}
- (void)layoutSidebar {
    NSSize s = self.sidebar.bounds.size;
    self.countLabel.frame = NSMakeRect(20,s.height-29,MAX(40,s.width-60),17);
    self.spinner.frame = NSMakeRect(s.width-34,s.height-27,14,14);
    self.listScroll.frame = NSMakeRect(8,82,MAX(40,s.width-16),MAX(20,s.height-121));
    [self.table setFrameSize:NSMakeSize(self.listScroll.contentSize.width,self.table.frame.size.height)];
    self.table.tableColumns.firstObject.width = self.listScroll.contentSize.width;
    self.listEmpty.frame = NSMakeRect(20,s.height/2,MAX(40,s.width-40),40);
    self.loadButton.frame = NSMakeRect(18,39,MAX(40,s.width-36),30);
    self.footer.frame = NSMakeRect(16,12,MAX(40,s.width-32),18);
}
- (void)layoutDetail {
    NSSize s = self.detail.bounds.size;
    self.detailKind.frame = NSMakeRect(28,s.height-36,MAX(40,s.width-266),18);
    self.idButton.frame = NSMakeRect(s.width-220,s.height-42,110,28);
    self.messageButton.frame = NSMakeRect(s.width-108,s.height-42,88,28);
    self.detailScroll.frame = NSMakeRect(0,0,s.width,MAX(40,s.height-57));
    [self.detailText setFrameSize:NSMakeSize(self.detailScroll.contentSize.width,MAX(1,self.detailText.frame.size.height))];
}
- (CGFloat)splitView:(NSSplitView *)split constrainMinCoordinate:(CGFloat)value ofSubviewAt:(NSInteger)index { (void)split; (void)value; (void)index; return 300; }
- (CGFloat)splitView:(NSSplitView *)split constrainMaxCoordinate:(CGFloat)value ofSubviewAt:(NSInteger)index { (void)value; (void)index; return MIN(520,split.bounds.size.width-480); }
- (void)splitView:(NSSplitView *)split resizeSubviewsWithOldSize:(NSSize)oldSize {
    (void)oldSize; CGFloat width = MAX(300,MIN(self.sidebar.frame.size.width ?: 400,split.bounds.size.width-480));
    self.sidebar.frame = NSMakeRect(0,0,width,split.bounds.size.height);
    self.detail.frame = NSMakeRect(width+split.dividerThickness,0,split.bounds.size.width-width-split.dividerThickness,split.bounds.size.height);
}
- (void)loadNextPage:(id)sender {
    (void)sender; if (self.loading || self.closed || !self.hasMore) return;
    self.loading = YES; self.loadError = nil; NSUInteger generation = ++self.generation;
    NSArray *arguments = TGCommitLogArguments(self.revision,self.entries.count);
    TGRepositoryService *service = self.service;
    [self updateStatus]; if (!self.entries.count) [self displaySelection];
    __weak TGCommitLogBrowser *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *error = nil; NSString *text = [service runGit:arguments error:&error];
        NSArray *page = error ? nil : TGParseCommitLog(text,&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            TGCommitLogBrowser *browser = weakSelf;
            if (!browser || browser.closed || browser.generation != generation) return;
            browser.loading = NO; browser.loadError = error.localizedDescription;
            if (!error) {
                browser.hasMore = page.count > TGLogPageSize;
                NSArray *batch = [page subarrayWithRange:NSMakeRange(0,MIN(page.count,TGLogPageSize))];
                browser.entries = [browser.entries arrayByAddingObjectsFromArray:batch];
            }
            [browser filterEntries];
        });
    });
}
- (void)updateStatus {
    self.countLabel.stringValue = self.search.stringValue.length
        ? [NSString stringWithFormat:@"匹配 %lu 条  /  已加载 %lu 条",(unsigned long)self.filteredEntries.count,(unsigned long)self.entries.count]
        : [NSString stringWithFormat:@"%@ %lu 条提交",self.hasMore ? @"已加载" : @"共",(unsigned long)self.entries.count];
    self.loadButton.enabled = !self.loading && self.hasMore;
    self.loadButton.title = self.loading ? @"正在加载…" : self.loadError ? @"重试加载" : self.hasMore ? @"加载更早的提交" : @"已到历史起点";
    self.footer.stringValue = self.loadError ? @"读取失败，可重试" : self.search.stringValue.length && self.hasMore ? @"搜索范围：已加载的提交" : @"↑ ↓ 选择提交  ·  只读浏览";
    self.footer.toolTip = self.loadError ?: self.footer.stringValue;
    self.listEmpty.hidden = self.filteredEntries.count != 0;
    self.listEmpty.stringValue = self.loading ? @"正在加载提交…" : self.loadError ? @"暂时无法读取，请重试" : self.search.stringValue.length ? @"没有匹配的提交" : @"没有可显示的提交";
    if (self.loading) [self.spinner startAnimation:nil]; else [self.spinner stopAnimation:nil];
}
- (void)controlTextDidChange:(NSNotification *)notification { if (notification.object == self.search) [self filterEntries]; }
- (void)filterEntries {
    NSString *query = [self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *selectedOID = self.selectedEntry[@"oid"];
    NSPoint position = self.listScroll.contentView.bounds.origin;
    self.filteredEntries = [self.entries filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *entry, NSDictionary *bindings) {
        (void)bindings; if (!query.length) return YES;
        for (NSString *key in @[@"message",@"subject",@"author",@"email",@"committer",@"committerEmail",@"oid",@"refs"])
            if ([entry[key] rangeOfString:query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location != NSNotFound) return YES;
        return NO;
    }]];
    NSUInteger selected = [self.filteredEntries indexOfObjectPassingTest:^BOOL(NSDictionary *entry, NSUInteger i, BOOL *stop) { (void)i; (void)stop; return [entry[@"oid"] isEqual:selectedOID]; }];
    self.changingSelection = YES; [self.table reloadData];
    if (self.filteredEntries.count) [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:selected == NSNotFound ? 0 : selected] byExtendingSelection:NO];
    else [self.table deselectAll:nil];
    self.changingSelection = NO;
    if (selected != NSNotFound) { [self.listScroll.contentView scrollToPoint:position]; [self.listScroll reflectScrolledClipView:self.listScroll.contentView]; }
    else if (self.filteredEntries.count) [self.table scrollRowToVisible:0];
    [self displaySelection]; [self updateStatus];
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { (void)table; return self.filteredEntries.count; }
- (NSTableRowView *)tableView:(NSTableView *)table rowViewForRow:(NSInteger)row {
    (void)table; (void)row; return [[TGLogRow alloc] initWithFrame:NSZeroRect];
}
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    (void)column; TGLogCell *cell = [table makeViewWithIdentifier:@"commit" owner:self];
    if (!cell) { cell = [[TGLogCell alloc] initWithFrame:NSMakeRect(0,0,table.bounds.size.width,78)]; cell.identifier = @"commit"; }
    NSDictionary *entry = self.filteredEntries[row];
    cell.textField.stringValue = [entry[@"subject"] length] ? entry[@"subject"] : @"（无提交说明）";
    BOOL merge = [[entry[@"parents"] componentsSeparatedByString:@" "] count] > 1;
    cell.metadata.stringValue = [NSString stringWithFormat:@"%@%@%@",entry[@"author"],merge ? @"  ·  合并" : @"",[entry[@"refs"] length] ? [@"  ·  " stringByAppendingString:entry[@"refs"]] : @""];
    cell.hashLabel.stringValue = TGLogShortOID(entry[@"oid"]);
    NSString *date = TGLogDate(entry[@"commitDate"]); cell.stamp.stringValue = [date substringToIndex:MIN(date.length,(NSUInteger)16)];
    cell.stamp.toolTip = [@"提交时间：" stringByAppendingString:date];
    cell.toolTip = [NSString stringWithFormat:@"%@\n%@\n%@",entry[@"subject"],cell.metadata.stringValue,entry[@"oid"]];
    [cell resizeSubviewsWithOldSize:cell.bounds.size]; [cell setBackgroundStyle:cell.backgroundStyle]; return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification { (void)notification; if (!self.changingSelection) [self displaySelection]; }
- (void)append:(NSString *)text to:(NSMutableAttributedString *)content size:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color spacing:(CGFloat)spacing mono:(BOOL)mono {
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new]; paragraph.lineSpacing = 4; paragraph.paragraphSpacing = spacing;
    paragraph.lineBreakMode = mono ? NSLineBreakByCharWrapping : NSLineBreakByWordWrapping;
    NSFont *font = mono ? [NSFont monospacedSystemFontOfSize:size weight:weight] : [NSFont systemFontOfSize:size weight:weight];
    [content appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:paragraph}]];
}
- (void)displaySelection {
    NSInteger row = self.table.selectedRow;
    NSDictionary *entry = row >= 0 && row < (NSInteger)self.filteredEntries.count ? self.filteredEntries[row] : nil;
    BOOL preservePosition = entry && [entry[@"oid"] isEqual:self.selectedEntry[@"oid"]];
    NSPoint previousPosition = self.detailScroll.contentView.bounds.origin;
    self.selectedEntry = entry; self.idButton.enabled = self.messageButton.enabled = entry != nil;
    NSMutableAttributedString *content = [NSMutableAttributedString new];
    self.detailKind.stringValue = @"提交详情";
    if (!entry) {
        NSString *title = self.loading ? @"正在读取历史…" : self.loadError ? @"未能加载提交日志" : self.search.stringValue.length ? @"没有找到匹配的提交" : @"选择一条提交";
        [self append:[title stringByAppendingString:@"\n"] to:content size:21 weight:NSFontWeightSemibold color:NSColor.labelColor spacing:12 mono:NO];
        NSString *help = self.loadError ?: (self.search.stringValue.length ? @"试试提交说明、作者、邮箱或提交 ID。搜索仅包含已加载的历史；可加载更早的提交后继续查找。" : @"左侧选择提交后，可在这里阅读完整说明和版本信息。");
        [self append:help to:content size:13 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor spacing:0 mono:NO];
    } else {
        NSArray *parents = [entry[@"parents"] length] ? [entry[@"parents"] componentsSeparatedByString:@" "] : @[];
        self.detailKind.stringValue = parents.count > 1 ? @"合并提交" : @"提交详情";
        NSString *subject = [entry[@"subject"] length] ? entry[@"subject"] : @"（无提交说明）";
        [self append:[subject stringByAppendingString:@"\n"] to:content size:23 weight:NSFontWeightSemibold color:NSColor.labelColor spacing:16 mono:NO];
        if ([entry[@"refs"] length]) [self append:[entry[@"refs"] stringByAppendingString:@"\n"] to:content size:12 weight:NSFontWeightMedium color:TGDiffColor(@"TeaGit.Log.Ref",0x327957,0x8dcfac) spacing:12 mono:NO];
        [self append:[NSString stringWithFormat:@"%@  ·  %@\n",entry[@"author"],TGLogDate(entry[@"commitDate"])] to:content size:12 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor spacing:5 mono:NO];
        [self append:[entry[@"oid"] stringByAppendingString:@"\n"] to:content size:11 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor spacing:23 mono:YES];
        [self append:@"完整提交说明\n" to:content size:11 weight:NSFontWeightSemibold color:NSColor.secondaryLabelColor spacing:8 mono:NO];
        NSString *message = [entry[@"message"] length] ? entry[@"message"] : @"此提交没有填写说明。";
        [self append:[message stringByAppendingString:@"\n"] to:content size:14 weight:NSFontWeightRegular color:NSColor.labelColor spacing:3 mono:NO];
        [self append:@"\n版本信息\n" to:content size:11 weight:NSFontWeightSemibold color:NSColor.secondaryLabelColor spacing:14 mono:NO];
        NSArray *metadata = @[
            @[@"作者",[NSString stringWithFormat:@"%@  <%@>",entry[@"author"],entry[@"email"]]],
            @[@"创作时间",TGLogDate(entry[@"authorDate"])],
            @[@"提交者",[NSString stringWithFormat:@"%@  <%@>",entry[@"committer"],entry[@"committerEmail"]]],
            @[@"提交时间",TGLogDate(entry[@"commitDate"])],
            @[@"父提交",parents.count ? [parents componentsJoinedByString:@"\n"] : @"无 · 历史起点"]
        ];
        for (NSArray *item in metadata) {
            [self append:[item[0] stringByAppendingString:@"\n"] to:content size:10 weight:NSFontWeightMedium color:NSColor.secondaryLabelColor spacing:2 mono:NO];
            [self append:[item[1] stringByAppendingString:@"\n"] to:content size:12 weight:NSFontWeightRegular color:NSColor.labelColor spacing:13 mono:[item[0] isEqual:@"提交 ID"] || [item[0] isEqual:@"父提交"]];
        }
    }
    [self.detailText.textStorage setAttributedString:content];
    if (preservePosition) {
        [self.detailText.layoutManager ensureLayoutForTextContainer:self.detailText.textContainer];
        [self.detailScroll.contentView scrollToPoint:previousPosition]; [self.detailScroll reflectScrolledClipView:self.detailScroll.contentView];
    } else { [self.detailText setSelectedRange:NSMakeRange(0,0)]; [self.detailText scrollRangeToVisible:NSMakeRange(0,0)]; }
}
- (void)copyCommitID:(id)sender {
    (void)sender; if (!self.selectedEntry) return;
    [NSPasteboard.generalPasteboard clearContents]; [NSPasteboard.generalPasteboard setString:self.selectedEntry[@"oid"] forType:NSPasteboardTypeString];
}
- (void)copyCommitMessage:(id)sender {
    (void)sender; if (!self.selectedEntry) return;
    [NSPasteboard.generalPasteboard clearContents]; [NSPasteboard.generalPasteboard setString:self.selectedEntry[@"message"] forType:NSPasteboardTypeString];
}
@end
