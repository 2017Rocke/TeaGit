// Included after TGAppDelegate so graph tools share the native model types.
@interface TGOverviewView : NSView
@property(nonatomic, weak) TGGraphCanvasView *graph;
@property(nonatomic, weak) NSScrollView *scroll;
@end
@implementation TGOverviewView
- (BOOL)isFlipped { return YES; }
- (CGFloat)scale { return MIN((self.bounds.size.width-12)/MAX(1,self.graph.revisionLayout.size.width),(self.bounds.size.height-12)/MAX(1,self.graph.revisionLayout.size.height)); }
- (void)drawRect:(NSRect)dirty {
    (void)dirty; [[NSColor.whiteColor colorWithAlphaComponent:0.95] setFill];NSRectFill(self.bounds);
    CGFloat scale=self.scale;
    [NSGraphicsContext saveGraphicsState];[[NSBezierPath bezierPathWithRect:self.bounds] addClip];NSAffineTransform *t=[NSAffineTransform transform];[t translateXBy:6 yBy:6];[t scaleBy:scale];[t concat];
    [NSColor.grayColor setStroke];
    for (NSArray<NSValue *> *points in self.graph.revisionLayout.edgePaths.allValues) {
        NSBezierPath *path=[NSBezierPath bezierPath];[path moveToPoint:points.firstObject.pointValue];
        for (NSUInteger i=1;i<points.count;i++) [path lineToPoint:points[i].pointValue];
        path.lineWidth=0.5/scale;[path stroke];
    }
    for (TGCommit *c in self.graph.revisionLayout.visibleCommits) {
        [(c.refs.count?[self.graph colorForRef:c.refs.firstObject]:NSColor.lightGrayColor) setFill];NSRectFill(self.graph.revisionLayout.nodeRects[c.oid].rectValue);
    }
    NSRect view=NSIntersectionRect(NSOffsetRect(self.scroll.contentView.bounds,-self.graph.graphOffset.x,-self.graph.graphOffset.y),NSMakeRect(0,0,self.graph.revisionLayout.size.width,self.graph.revisionLayout.size.height));
    [[NSColor.systemBlueColor colorWithAlphaComponent:0.12] setFill];NSRectFillUsingOperation(view,NSCompositingOperationSourceOver);
    [NSColor.systemBlueColor setStroke];NSBezierPath *frame=[NSBezierPath bezierPathWithRect:view];frame.lineWidth=1/scale;[frame stroke];
    [NSGraphicsContext restoreGraphicsState];[NSColor.separatorColor setStroke];[NSBezierPath strokeRect:NSInsetRect(self.bounds,0.5,0.5)];
}
- (void)navigate:(NSEvent *)event {
    NSPoint p=[self convertPoint:event.locationInWindow fromView:nil];NSSize size=self.scroll.contentView.bounds.size;
    if ([self.graph.delegate respondsToSelector:@selector(graphCanvasDidBeginPanning)]) [self.graph.delegate graphCanvasDidBeginPanning];
    [self.graph scrollPoint:NSMakePoint((p.x-6)/self.scale+self.graph.graphOffset.x-size.width/2,(p.y-6)/self.scale+self.graph.graphOffset.y-size.height/2)];
    [self setNeedsDisplay:YES];
}
- (void)mouseDown:(NSEvent *)event { [self navigate:event]; }
- (void)mouseDragged:(NSEvent *)event { [self navigate:event]; }
@end

static NSString *TGXML(NSString *value) {
    return [[[[[value stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"] stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"] stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"] stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"] stringByReplacingOccurrencesOfString:@"'" withString:@"&apos;"];
}
static NSString *TGColorHex(NSColor *color) {
    color=[color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return [NSString stringWithFormat:@"#%02x%02x%02x",(int)round(color.redComponent*255),(int)round(color.greenComponent*255),(int)round(color.blueComponent*255)];
}
static NSString *TGGraphSVG(TGGraphCanvasView *view) {
    TGRevisionLayout *layout=view.revisionLayout;
    NSMutableString *s=[NSMutableString stringWithFormat:@"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%.2f\" height=\"%.2f\" viewBox=\"0 0 %.2f %.2f\"><rect width=\"100%%\" height=\"100%%\" fill=\"white\"/><defs><marker id=\"arrow\" viewBox=\"-10 -5 12 10\" refX=\"0\" refY=\"0\" markerUnits=\"userSpaceOnUse\" markerWidth=\"12\" markerHeight=\"10\" orient=\"auto-start-reverse\"><path d=\"M -4.8 0 L -7.391 -3.061 L 0 0 L -7.391 3.061 Z\" fill=\"none\" stroke=\"#333\" stroke-width=\"2\"/></marker></defs>",layout.size.width,layout.size.height,layout.size.width,layout.size.height];
    for (NSString *key in [layout.edgePaths.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSMutableArray *points=[NSMutableArray array];for (NSValue *p in layout.edgePaths[key]) [points addObject:[NSString stringWithFormat:@"%.3f,%.3f",p.pointValue.x,p.pointValue.y]];
        [s appendFormat:@"<polyline points=\"%@\" fill=\"none\" stroke=\"#333\" stroke-width=\"2\" marker-%@=\"url(#arrow)\"/>",[points componentsJoinedByString:@" "],view.arrowsToDescendants?@"start":@"end"];
    }
    for (TGCommit *c in layout.visibleCommits) {
        NSRect r=layout.nodeRects[c.oid].rectValue;NSArray *refs=TGNodeRefs(c,view.model),*labels=TGNodeLabels(c,view.model);
        [s appendFormat:@"<defs><clipPath id=\"n%@\"><rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\" rx=\"5\"/></clipPath></defs><g clip-path=\"url(#n%@)\">",c.oid,r.origin.x,r.origin.y,r.size.width,r.size.height,c.oid];
        for(NSUInteger i=0;i<labels.count;i++) {
            TGRef *ref=i<refs.count?refs[i]:nil;NSColor *color=ref?[view colorForRef:ref]:[NSColor colorWithSRGBRed:1 green:0.9 blue:0.9 alpha:1];
            [s appendFormat:@"<rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"25\" fill=\"%@\"/><text x=\"%.2f\" y=\"%.2f\" font-family=\"Menlo,monospace\" font-size=\"12\" fill=\"%@\">%@</text>",r.origin.x,r.origin.y+i*25,r.size.width,TGColorHex(color),r.origin.x+20,r.origin.y+i*25+18,TGColorHex(TGGraphTextColor(color)),TGXML(labels[i])];
        }
        [s appendString:@"</g>"];
    }
    [s appendString:@"</svg>"];return s;
}

static NSData *TGGraphExportData(TGGraphCanvasView *view, NSString *ext) {
    if([ext isEqual:@"svg"]) return [TGGraphSVG(view) dataUsingEncoding:NSUTF8StringEncoding];
    if([ext isEqual:@"dot"] || [ext isEqual:@"gv"]) {
        NSMutableString *dot=[NSMutableString stringWithString:@"digraph TeaGit {\nrankdir=TB;\nnode [shape=box];\n"];
        for(TGCommit *c in view.revisionLayout.visibleCommits) {
            NSMutableArray *labels=[NSMutableArray array];
            for(NSString *name in TGNodeLabels(c,view.model)) [labels addObject:[[name stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
            [dot appendFormat:@"\"%@\" [label=\"%@\"];\n",c.oid,[labels componentsJoinedByString:@"\\n"]];
            for(NSString *parent in view.revisionLayout.displayParents[c.oid]) [dot appendFormat:@"\"%@\" -> \"%@\";\n",view.arrowsToDescendants?parent:c.oid,view.arrowsToDescendants?c.oid:parent];
        }
        [dot appendString:@"}\n"];return [dot dataUsingEncoding:NSUTF8StringEncoding];
    }
    TGGraphCanvasView *snapshot=[[TGGraphCanvasView alloc] initWithFrame:NSMakeRect(0,0,view.revisionLayout.size.width,view.revisionLayout.size.height)];
    snapshot.model=view.model;snapshot.revisionLayout=view.revisionLayout;snapshot.arrowsToDescendants=view.arrowsToDescendants;
    if([ext isEqual:@"pdf"]) return [snapshot dataWithPDFInsideRect:snapshot.bounds];
    NSDictionary *formats=@{@"png":@(NSBitmapImageFileTypePNG),@"jpg":@(NSBitmapImageFileTypeJPEG),@"jpeg":@(NSBitmapImageFileTypeJPEG),@"tif":@(NSBitmapImageFileTypeTIFF),@"tiff":@(NSBitmapImageFileTypeTIFF),@"gif":@(NSBitmapImageFileTypeGIF),@"bmp":@(NSBitmapImageFileTypeBMP)};
    if(!formats[ext]) return nil;
    CGFloat scale=MIN(1,MIN(8192/snapshot.bounds.size.width,8192/snapshot.bounds.size.height));
    NSInteger w=MAX(1,ceil(snapshot.bounds.size.width*scale)),h=MAX(1,ceil(snapshot.bounds.size.height*scale));
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap=CGBitmapContextCreate(NULL,w,h,8,w*4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);if(!bitmap) return nil;
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:bitmap flipped:YES]];
    CGContextTranslateCTM(bitmap,0,h);CGContextScaleCTM(bitmap,scale,-scale);
    [snapshot drawRect:snapshot.bounds];[NSGraphicsContext restoreGraphicsState];
    CGImageRef cgImage=CGBitmapContextCreateImage(bitmap);NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithCGImage:cgImage];CGImageRelease(cgImage);CGContextRelease(bitmap);
    return [rep representationUsingType:[formats[ext] unsignedIntegerValue] properties:@{NSImageCompressionFactor:@0.95}];
}

@implementation TGAppDelegate (GraphTools)
- (NSMenu *)graphCanvasMenu { return [self graphToolsMenu]; }
- (NSMenu *)graphToolsMenu {
    NSMenu *menu=[NSMenu new];
    NSArray *items=@[@[@"原始大小 100%",@"graphZoom100:"],@[@"指定缩放比例…",@"graphZoomPercent:"],@[@"适应宽度",@"fitGraphWidth:"],@[@"适应高度",@"graphFitHeight:"],@[@"显示整张图",@"graphFitAll:"],@[@"导航缩略图",@"toggleGraphOverview:"],@[@"箭头指向后代",@"toggleGraphArrows:"],@[@"—",@""],@[@"显示所有标签",@"toggleGraphTags:"],@[@"显示分叉与合并",@"toggleGraphBranchings:"],@[@"筛选分支与范围…",@"filterGraph:"],@[@"查找…",@"findInGraph:"],@[@"查找下一个",@"findNextInGraph:"],@[@"—",@""],@[@"比较选中的两个提交",@"compareSelectedGraph:"],@[@"查看统一差异",@"unifiedGraphDiff:"],@[@"与 HEAD 比较",@"compareGraphWithHEAD:"],@[@"与工作区比较",@"compareGraphWithWorktree:"],@[@"查看提交日志",@"showGraphLog:"],@[@"浏览该版本文件",@"browseGraphRevision:"],@[@"复制提交 ID",@"copyGraphOID:"],@[@"复制引用名称",@"copyGraphRefs:"],@[@"切换到选中分支或提交…",@"switchGraphRevision:"],@[@"删除选中引用…",@"deleteGraphReference:"],@[@"—",@""],@[@"导出关系图…",@"exportGraph:"]];
    for (NSArray *entry in items) {
        if (![entry[1] length]) { [menu addItem:NSMenuItem.separatorItem];continue; }
        NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:entry[0] action:NSSelectorFromString(entry[1]) keyEquivalent:@""];item.target=self;[menu addItem:item];
    }
    return menu;
}
- (void)installGraphTools:(NSView *)toolbar {
    NSPopUpButton *button=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(342,8,76,28) pullsDown:YES];
    button.menu=[self graphToolsMenu];[button.menu insertItemWithTitle:@"图形" action:nil keyEquivalent:@"" atIndex:0];[toolbar addSubview:button];
    self.graphCountLabel.frame=NSMakeRect(430,13,MAX(0,toolbar.bounds.size.width-442),18);
    TGOverviewView *overview=[[TGOverviewView alloc] initWithFrame:NSMakeRect(self.graphWorkspace.bounds.size.width-112,12,100,200)];
    overview.graph=self.graphView;overview.scroll=self.graphScrollView;overview.autoresizingMask=NSViewMinXMargin|NSViewMaxYMargin;overview.hidden=![NSUserDefaults.standardUserDefaults boolForKey:@"GraphOverview"];
    self.graphView.arrowsToDescendants=[NSUserDefaults.standardUserDefaults boolForKey:@"GraphArrowsToDescendants"];
    self.graphOverview=overview;[self.graphWorkspace addSubview:overview];
    NSMenu *main=[NSMenu new],*appMenu=[NSMenu new],*fileMenu=[NSMenu new],*edit=[NSMenu new];NSMenuItem *appItem=[NSMenuItem new],*fileItem=[[NSMenuItem alloc] initWithTitle:@"文件" action:nil keyEquivalent:@""],*editItem=[[NSMenuItem alloc] initWithTitle:@"编辑" action:nil keyEquivalent:@""],*graphItem=[[NSMenuItem alloc] initWithTitle:@"关系图" action:nil keyEquivalent:@""];
    appItem.submenu=appMenu;fileItem.submenu=fileMenu;editItem.submenu=edit;graphItem.submenu=[self graphToolsMenu];[main addItem:appItem];[main addItem:fileItem];[main addItem:editItem];[main addItem:graphItem];
    NSMenuItem *compareFiles=[fileMenu addItemWithTitle:@"比较两个文件…" action:@selector(compareTwoFiles:) keyEquivalent:@"o"]; compareFiles.keyEquivalentModifierMask=NSEventModifierFlagCommand|NSEventModifierFlagShift; compareFiles.target=self; [fileMenu addItem:NSMenuItem.separatorItem]; [fileMenu addItemWithTitle:@"关闭窗口" action:@selector(performClose:) keyEquivalent:@"w"];
    [appMenu addItemWithTitle:@"关于 TeaGit" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];[appMenu addItem:NSMenuItem.separatorItem];[appMenu addItemWithTitle:@"退出 TeaGit" action:@selector(terminate:) keyEquivalent:@"q"];
    for (NSArray *entry in @[@[@"剪切",@"cut:",@"x"],@[@"复制",@"copy:",@"c"],@[@"粘贴",@"paste:",@"v"],@[@"全选",@"selectAll:",@"a"]]) [edit addItemWithTitle:entry[0] action:NSSelectorFromString(entry[1]) keyEquivalent:entry[2]];
    NSMenuItem *find=[edit addItemWithTitle:@"查找…" action:@selector(findInGraph:) keyEquivalent:@"f"];find.target=self;
    NSMenuItem *next=[edit addItemWithTitle:@"查找下一个" action:@selector(findNextInGraph:) keyEquivalent:@"g"];next.target=self;
    NSApp.mainMenu=main;
    self.graphScrollView.contentView.postsBoundsChangedNotifications=YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(graphOverviewChanged:) name:NSViewBoundsDidChangeNotification object:self.graphScrollView.contentView];
}
- (void)graphOverviewChanged:(NSNotification *)n { (void)n;[self.graphOverview setNeedsDisplay:YES]; }
- (void)toggleGraphOverview:(id)sender { (void)sender;self.graphOverview.hidden=!self.graphOverview.hidden;[NSUserDefaults.standardUserDefaults setBool:!self.graphOverview.hidden forKey:@"GraphOverview"];[self.graphOverview setNeedsDisplay:YES]; }
- (void)toggleGraphArrows:(id)sender { (void)sender;self.graphView.arrowsToDescendants=!self.graphView.arrowsToDescendants;[NSUserDefaults.standardUserDefaults setBool:self.graphView.arrowsToDescendants forKey:@"GraphArrowsToDescendants"];[self.graphView setNeedsDisplay:YES]; }
- (void)toggleGraphTags:(id)sender { (void)sender;self.graphOptions.showTags=!self.graphOptions.showTags;[NSUserDefaults.standardUserDefaults setBool:self.graphOptions.showTags forKey:@"GraphShowTags"];[self refreshRepository:nil]; }
- (void)toggleGraphBranchings:(id)sender { (void)sender;self.graphOptions.showBranchings=!self.graphOptions.showBranchings;[NSUserDefaults.standardUserDefaults setBool:self.graphOptions.showBranchings forKey:@"GraphShowBranchings"];[self refreshRepository:nil]; }
- (void)setGraphScale:(CGFloat)scale {
    NSRect visible=self.graphView.visibleRect;[self zoomGraphByFactor:scale/self.graphScrollView.magnification anchor:NSMakePoint(NSMidX(visible),NSMidY(visible))];
}
- (void)graphZoomPercent:(id)sender {
    (void)sender;NSAlert *alert=[NSAlert new];alert.messageText=@"缩放比例（1%–200%）";
    NSTextField *field=[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,200,24)];field.stringValue=[NSString stringWithFormat:@"%.0f",self.graphScrollView.magnification*100];alert.accessoryView=field;
    [alert addButtonWithTitle:@"应用"];[alert addButtonWithTitle:@"取消"];
    if([alert runModal]==NSAlertFirstButtonReturn) [self setGraphScale:MAX(0.01,MIN(2,field.doubleValue/100))];
}
- (void)graphZoom100:(id)sender { (void)sender;[self setGraphScale:1]; }
- (void)graphFitHeight:(id)sender { (void)sender;[self setGraphScale:MIN(2,self.graphScrollView.contentSize.height/MAX(1,self.graphView.revisionLayout.size.height))];[self centerGraphAtTop]; }
- (void)graphFitAll:(id)sender { (void)sender;NSSize s=self.graphView.revisionLayout.size,v=self.graphScrollView.contentSize;[self setGraphScale:MIN(2,MIN(v.width/MAX(1,s.width),v.height/MAX(1,s.height)))];[self centerGraphAtTop]; }
- (TGCommit *)graphSelectedCommit { NSInteger i=self.graphView.selectedRow;return i>=0 && i<(NSInteger)self.graphView.model.commits.count?self.graphView.model.commits[i]:nil; }
- (TGCommit *)graphSecondCommit { NSInteger i=self.graphView.secondarySelectedRow;return i>=0 && i<(NSInteger)self.graphView.model.commits.count?self.graphView.model.commits[i]:nil; }
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL a=item.action;
    if (a==@selector(compareTwoFiles:)) return YES;
    if (a==@selector(toggleGraphOverview:)) item.state=self.graphOverview.hidden?NSControlStateValueOff:NSControlStateValueOn;
    if (a==@selector(toggleGraphArrows:)) item.state=self.graphView.arrowsToDescendants?NSControlStateValueOn:NSControlStateValueOff;
    if (a==@selector(toggleGraphTags:)) item.state=self.graphOptions.showTags?NSControlStateValueOn:NSControlStateValueOff;
    if (a==@selector(toggleGraphBranchings:)) item.state=self.graphOptions.showBranchings?NSControlStateValueOn:NSControlStateValueOff;
    if (a==@selector(switchGraphRevision:) || a==@selector(deleteGraphReference:)) return self.service && self.graphSelectedCommit && !self.graphSecondCommit;
    if ((a==@selector(compareSelectedGraph:) || a==@selector(unifiedGraphDiff:))) return self.service && self.graphSelectedCommit && self.graphSecondCommit;
    if (a==@selector(copyGraphOID:) || a==@selector(copyGraphRefs:)) return self.graphSelectedCommit!=nil;
    if (a==@selector(compareGraphWithHEAD:) || a==@selector(compareGraphWithWorktree:) || a==@selector(showGraphLog:) || a==@selector(browseGraphRevision:)) return self.service && self.graphSelectedCommit;
    return self.model && self.graphView.graphOnly;
}
- (void)showGraphText:(NSString *)text title:(NSString *)title {
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,920,650) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    window.title=title;window.releasedWhenClosed=NO;window.delegate=self;
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:window.contentView.bounds];scroll.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;scroll.hasVerticalScroller=YES;scroll.hasHorizontalScroller=YES;
    NSTextView *view=[[NSTextView alloc] initWithFrame:scroll.bounds];view.editable=NO;view.font=[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];view.string=text?:@"";view.autoresizingMask=NSViewWidthSizable;scroll.documentView=view;window.contentView=scroll;
    if (!self.graphDetailWindows) self.graphDetailWindows=[NSMutableArray array];[self.graphDetailWindows addObject:window];[window center];[window makeKeyAndOrderFront:nil];
}
- (void)windowWillClose:(NSNotification *)notification { if (notification.object!=self.window) {
        [self.graphDetailWindows removeObject:notification.object];
        for(NSWindowController *browser in self.graphBrowsers.copy) if(browser.window==notification.object) [self.graphBrowsers removeObject:browser];
    } }
- (void)runGraphRead:(NSArray<NSString *> *)arguments title:(NSString *)title {
    TGRepositoryService *service=self.service;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{ NSError *error=nil;NSString *text=[service runGit:arguments error:&error];dispatch_async(dispatch_get_main_queue(),^{[self showGraphText:text.length?text:(error.localizedDescription?:@"没有差异。") title:title];}); });
}
- (void)unifiedGraphDiff:(id)sender {
    (void)sender;if(!self.graphSelectedCommit || !self.graphSecondCommit) return;
    TGRevisionBrowser *browser=[self openRevisionBrowserWithOther:self.graphSecondCommit.oid];browser.mode.selectedSegment=1;[browser layoutDetail];
}
- (TGRevisionBrowser *)openRevisionBrowserWithOther:(NSString *)other {
    if (!self.graphSelectedCommit) return nil;
    TGRevisionBrowser *browser=[[TGRevisionBrowser alloc] initWithService:self.service revision:self.graphSelectedCommit.oid other:other];
    TGCommit *a=self.graphSelectedCommit,*b=[other isEqual:@"HEAD"]?self.model.commitByOID[self.model.currentOID]:self.graphView.model.commitByOID[other?:@""];
    TGRef *left=TGNodeRefs(a,self.graphView.model).firstObject,*right=b?TGNodeRefs(b,self.graphView.model).firstObject:nil;
    browser.revisionLabel=left.name?:a.shortOID;
    browser.otherLabel=[other isEqual:@"HEAD"]?[@"HEAD · " stringByAppendingString:self.model.currentRefName?:@""]:(right.name?:browser.otherLabel);
    [browser updateTitles];
    if (!self.graphBrowsers) self.graphBrowsers=[NSMutableArray array];[self.graphBrowsers addObject:browser];browser.window.delegate=self;[browser showWindow:nil];return browser;
}
- (void)compareSelectedGraph:(id)sender { (void)sender;if(self.graphSecondCommit) [self openRevisionBrowserWithOther:self.graphSecondCommit.oid]; }
- (void)compareGraphWithHEAD:(id)sender { (void)sender;[self openRevisionBrowserWithOther:@"HEAD"]; }
- (void)compareGraphWithWorktree:(id)sender { (void)sender;[self openRevisionBrowserWithOther:@""]; }
- (void)showGraphLog:(id)sender {
    (void)sender; TGCommit *commit = self.graphSelectedCommit; if (!commit || !self.service) return;
    TGRef *ref = TGNodeRefs(commit,self.graphView.model).firstObject;
    TGCommitLogBrowser *browser = [[TGCommitLogBrowser alloc] initWithService:self.service revision:commit.oid label:ref.name ?: commit.shortOID];
    if (!self.graphBrowsers) self.graphBrowsers = [NSMutableArray array];
    [self.graphBrowsers addObject:browser]; browser.window.delegate = self; [browser showWindow:nil];
}
- (void)browseGraphRevision:(id)sender { (void)sender;[self openRevisionBrowserWithOther:nil]; }
- (void)copyGraphOID:(id)sender { (void)sender;if (!self.graphSelectedCommit) return;[NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:self.graphSelectedCommit.oid forType:NSPasteboardTypeString]; }
- (void)copyGraphRefs:(id)sender { (void)sender;if (!self.graphSelectedCommit) return;[NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:(self.graphSelectedCommit.refs.count?[[self.graphSelectedCommit.refs valueForKey:@"name"] componentsJoinedByString:@"\n"]:self.graphSelectedCommit.oid) forType:NSPasteboardTypeString]; }
- (void)runGraphChanges:(NSArray<NSArray<NSString *> *> *)commands title:(NSString *)title {
    TGRepositoryService *service=self.service;NSString *repo=self.repoPath;
    self.statusLabel.stringValue=title;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSError *error=nil;
        for(NSArray *command in commands) if (![service runGit:command error:&error]) break;
        dispatch_async(dispatch_get_main_queue(),^{
            if(error) [self showGraphText:error.localizedDescription title:title];
            if([self.repoPath isEqual:repo]) [self loadRepositoryAtPath:repo];
        });
    });
}
- (void)switchGraphRevision:(id)sender {
    (void)sender;TGCommit *commit=self.graphSelectedCommit;if(!commit || self.graphSecondCommit) return;
    NSMutableArray<TGRef *> *branches=[NSMutableArray array];for(TGRef *ref in commit.refs) if(ref.kind==TGRefKindLocal && ![ref.name isEqual:self.model.currentRefName]) [branches addObject:ref];
    NSAlert *alert=[NSAlert new];alert.messageText=@"切换工作区";alert.informativeText=@"选择要检出的分支或提交。Git 会拒绝覆盖有冲突的未提交改动。";[alert addButtonWithTitle:@"切换"];[alert addButtonWithTitle:@"取消"];
    NSPopUpButton *choice=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,420,28)];for(TGRef *ref in branches) [choice addItemWithTitle:ref.name];[choice addItemWithTitle:[@"分离 HEAD · " stringByAppendingString:commit.shortOID]];alert.accessoryView=choice;
    if([alert runModal]!=NSAlertFirstButtonReturn) return;
    NSArray *command=choice.indexOfSelectedItem<(NSInteger)branches.count?@[@"switch",@"--",branches[choice.indexOfSelectedItem].name]:@[@"switch",@"--detach",commit.oid];
    [self runGraphChanges:@[command] title:@"切换工作区"];
}
- (void)deleteGraphReference:(id)sender {
    (void)sender;if(!self.graphSelectedCommit || self.graphSecondCommit) return;
    NSMutableArray<TGRef *> *refs=[NSMutableArray array];
    for(TGRef *ref in self.graphSelectedCommit.refs) if(ref.fullName.length && !(ref.kind==TGRefKindLocal && [ref.name isEqual:self.model.currentRefName])) [refs addObject:ref];
    if(!refs.count) return;
    NSAlert *pick=[NSAlert new];pick.messageText=@"选择要删除的引用";[pick addButtonWithTitle:@"继续"];[pick addButtonWithTitle:@"取消"];
    NSPopUpButton *choice=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,420,28)];for(TGRef *ref in refs) [choice addItemWithTitle:ref.fullName];if(refs.count>1) [choice addItemWithTitle:@"所有可删除引用（逐项确认）"];pick.accessoryView=choice;
    if([pick runModal]!=NSAlertFirstButtonReturn) return;
    NSArray *selected=choice.indexOfSelectedItem==(NSInteger)refs.count?refs:@[refs[choice.indexOfSelectedItem]];
    NSMutableArray *commands=[NSMutableArray array];
    for(TGRef *ref in selected) {NSArray *command=[self deletionCommandForRef:ref];if(!command) return;[commands addObject:command];}
    [self runGraphChanges:commands title:@"删除选中引用"];
}
- (NSArray<NSString *> *)deletionCommandForRef:(TGRef *)ref {
    NSAlert *confirm=[NSAlert new];confirm.messageText=[@"删除 " stringByAppendingString:ref.fullName];confirm.alertStyle=NSAlertStyleWarning;
    NSArray *command=nil;
    if(ref.kind==TGRefKindRemote) {
        confirm.informativeText=@"可以删除远程服务器上的分支，或者只移除本机的远程跟踪引用。";[confirm addButtonWithTitle:@"删除远程分支"];[confirm addButtonWithTitle:@"仅删除本地引用"];[confirm addButtonWithTitle:@"取消"];
        NSModalResponse answer=[confirm runModal];if(answer!=NSAlertFirstButtonReturn && answer!=NSAlertSecondButtonReturn) return nil;
        if(answer==NSAlertFirstButtonReturn) {
            NSString *shortName=[ref.fullName substringFromIndex:13],*remote=nil;
            NSArray *remotes=[[self.service runGit:@[@"remote"] error:nil] componentsSeparatedByString:@"\n"];
            for(NSString *candidate in remotes) if(candidate.length && [shortName hasPrefix:[candidate stringByAppendingString:@"/"]] && candidate.length>remote.length) remote=candidate;
            if(!remote) {self.statusLabel.stringValue=@"找不到该跟踪引用对应的远程仓库";return nil;}
            NSString *branch=[shortName substringFromIndex:remote.length+1];
            command=@[@"push",@"--delete",@"--",remote,[@"refs/heads/" stringByAppendingString:branch]];
        } else command=@[@"update-ref",@"-d",ref.fullName,ref.objectOID?:ref.oid];
    } else if([ref.fullName isEqual:@"refs/stash"]) {
        confirm.informativeText=@"可以清空全部暂存记录，或者只删除最新一条 stash。";[confirm addButtonWithTitle:@"清空全部 stash"];[confirm addButtonWithTitle:@"仅删除最新一条"];[confirm addButtonWithTitle:@"取消"];
        NSModalResponse answer=[confirm runModal];if(answer!=NSAlertFirstButtonReturn && answer!=NSAlertSecondButtonReturn) return nil;command=answer==NSAlertFirstButtonReturn?@[@"stash",@"clear"]:@[@"stash",@"drop",@"stash@{0}"];
    } else {
        confirm.informativeText=@"删除引用后，尚未合并的提交可能无法再从分支列表中找到。";[confirm addButtonWithTitle:@"删除引用"];[confirm addButtonWithTitle:@"取消"];
        if([confirm runModal]!=NSAlertFirstButtonReturn) return nil;
        command=ref.kind==TGRefKindLocal?@[@"branch",@"-D",@"--",ref.name]:@[@"update-ref",@"-d",ref.fullName,ref.objectOID?:ref.oid];
    }
    return command;
}

- (void)filterGraph:(id)sender {
    (void)sender;NSAlert *alert=[NSAlert new];alert.messageText=@"筛选关系图";alert.informativeText=@"起点排除该提交及其祖先；终点包含所选引用的历史。可用空格填写多个分支或提交。";[alert addButtonWithTitle:@"应用"];[alert addButtonWithTitle:@"取消"];[alert addButtonWithTitle:@"重置"];
    NSView *accessory=[[NSView alloc] initWithFrame:NSMakeRect(0,0,420,104)];NSPopUpButton *scope=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,74,420,26)];[scope addItemsWithTitles:@[@"全部引用",@"仅本地分支",@"仅当前 HEAD"]];[scope selectItemAtIndex:self.graphOptions.scope];[accessory addSubview:scope];
    NSTextField *from=[[NSTextField alloc] initWithFrame:NSMakeRect(0,38,420,24)],*to=[[NSTextField alloc] initWithFrame:NSMakeRect(0,4,420,24)];from.placeholderString=@"起点（排除）：如 release/1.0";to.placeholderString=@"终点（包含）：如 main feature/topic";from.stringValue=self.graphOptions.fromRefs;to.stringValue=self.graphOptions.toRefs;[accessory addSubview:from];[accessory addSubview:to];alert.accessoryView=accessory;
    NSModalResponse result=[alert runModal];if(result!=NSAlertFirstButtonReturn && result!=NSAlertThirdButtonReturn) return;
    if(result==NSAlertThirdButtonReturn) {self.graphOptions.scope=0;self.graphOptions.fromRefs=@"";self.graphOptions.toRefs=@"";}
    else {self.graphOptions.scope=scope.indexOfSelectedItem;self.graphOptions.fromRefs=from.stringValue;self.graphOptions.toRefs=to.stringValue;}
    [self refreshRepository:nil];
}
- (void)findInGraph:(id)sender {
    for(TGRevisionBrowser *browser in self.graphBrowsers) if(browser.window==NSApp.keyWindow) {[browser findCode:NO];return;}
    (void)sender;NSAlert *alert=[NSAlert new];alert.messageText=@"查找提交或引用";[alert addButtonWithTitle:@"查找"];[alert addButtonWithTitle:@"取消"];
    NSView *accessory=[[NSView alloc] initWithFrame:NSMakeRect(0,0,400,102)];NSTextField *field=[[NSTextField alloc] initWithFrame:NSMakeRect(0,72,400,24)];field.stringValue=self.graphSearch?:@"";field.placeholderString=@"提交 ID、引用名称、作者或提交信息";[accessory addSubview:field];
    NSButton *regex=[NSButton checkboxWithTitle:@"正则表达式" target:nil action:nil],*matchCase=[NSButton checkboxWithTitle:@"区分大小写" target:nil action:nil];regex.frame=NSMakeRect(0,6,130,24);matchCase.frame=NSMakeRect(160,6,130,24);regex.state=self.graphSearchRegex;matchCase.state=self.graphSearchCase;[accessory addSubview:regex];[accessory addSubview:matchCase];NSButton *ref=[NSButton checkboxWithTitle:@"按引用表达式定位（如 main~3）" target:nil action:nil];ref.frame=NSMakeRect(0,38,380,24);ref.state=self.graphSearchRef;[accessory addSubview:ref];alert.accessoryView=accessory;
    if ([alert runModal]!=NSAlertFirstButtonReturn) return;self.graphSearchRef=ref.state==NSControlStateValueOn;self.graphSearchLastOID=nil;self.graphSearch=field.stringValue;self.graphSearchRegex=regex.state==NSControlStateValueOn;self.graphSearchCase=matchCase.state==NSControlStateValueOn;[self findNextInGraph:nil];
}
- (void)findNextInGraph:(id)sender {
    for(TGRevisionBrowser *browser in self.graphBrowsers) if(browser.window==NSApp.keyWindow) {[browser findCode:YES];return;}
    (void)sender;if (!self.graphSearch.length) {[self findInGraph:nil];return;}
    NSError *error=nil;NSRegularExpression *regex=self.graphSearchRegex && !self.graphSearchRef?[NSRegularExpression regularExpressionWithPattern:self.graphSearch options:self.graphSearchCase?0:NSRegularExpressionCaseInsensitive error:&error]:nil;
    if (error) {self.statusLabel.stringValue=error.localizedDescription;return;}
    NSString *resolved=nil;
    if (self.graphSearchRef) {
        resolved=[self.service runGit:@[@"rev-parse",@"--verify",@"--end-of-options",[self.graphSearch stringByAppendingString:@"^{commit}"]] error:&error];
        if (!resolved) {self.statusLabel.stringValue=error.localizedDescription?:@"找不到该引用";return;}
        resolved=[resolved stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    NSArray *commits=self.graphView.revisionLayout.visibleCommits;NSUInteger start=[commits indexOfObject:self.graphView.model.commitByOID[self.graphSearchLastOID?:@""]?:self.graphSelectedCommit];if(start==NSNotFound) start=commits.count?commits.count-1:0;
    for(NSUInteger n=0;n<commits.count;n++) {
        TGCommit *c=commits[(start+n+1)%commits.count];NSString *text=[NSString stringWithFormat:@"%@\n%@\n%@\n%@\n%@",c.oid,c.message?:c.subject,c.author,c.authorEmail?:@"",[[c.refs valueForKey:@"name"] componentsJoinedByString:@"\n"]];
        BOOL found=self.graphSearchRef?[c.oid isEqual:resolved]:regex?[regex firstMatchInString:text options:0 range:NSMakeRange(0,text.length)]!=nil:[text rangeOfString:self.graphSearch options:self.graphSearchCase?0:NSCaseInsensitiveSearch].location!=NSNotFound;
        if(found) {self.graphSearchLastOID=c.oid;
            BOOL select=!(NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift);
            if(select) {self.graphView.selectedRow=c.row;self.graphView.secondarySelectedRow=NSNotFound;}[self.graphView scrollRectToVisible:NSInsetRect([self.graphView revisionRectForOID:c.oid],-20,-20)];[self.graphView setNeedsDisplay:YES];if(select) [self graphCanvasDidSelectCommit:c];self.statusLabel.stringValue=@"已定位匹配的提交";return;}
    }
    self.statusLabel.stringValue=@"当前关系图中没有匹配项";
}
- (void)exportGraph:(id)sender {
    (void)sender;if (!self.graphView.revisionLayout) return;
    NSSavePanel *panel=[NSSavePanel savePanel];panel.nameFieldStringValue=@"TeaGit.svg";
    NSMutableArray *types=[NSMutableArray arrayWithArray:@[UTTypeSVG,UTTypePNG,UTTypePDF,UTTypeJPEG,UTTypeTIFF,UTTypeGIF,UTTypeBMP]];
    for(NSString *ext in @[@"dot",@"gv"]) [types addObject:[UTType typeWithFilenameExtension:ext]?:UTTypePlainText];
    panel.allowedContentTypes=types;panel.canSelectHiddenExtension=YES;
    if([panel runModal]!=NSModalResponseOK) return;
    NSData *data=TGGraphExportData(self.graphView,panel.URL.pathExtension.lowercaseString);NSError *error=nil;
    if (!data || ![data writeToURL:panel.URL options:NSDataWritingAtomic error:&error]) {self.statusLabel.stringValue=error.localizedDescription?:@"不支持该格式或导出失败";return;}
    self.statusLabel.stringValue=[@"已导出：" stringByAppendingString:panel.URL.lastPathComponent];
}

@end
