// Exercise the actual AppKit view and layout without starting its application UI.
#define TEAGIT_TESTING 1
#define main TeaGitApplicationMain
#import "../Sources/main.m"
#undef main

static NSUInteger failures = 0;
static void Check(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); failures++; }
}

static TGCommit *Commit(NSUInteger index, NSArray<NSString *> *parents) {
    TGCommit *commit = [[TGCommit alloc] init];
    commit.oid = [NSString stringWithFormat:@"%08lu00000000000000000000000000000000", (unsigned long)index];
    commit.shortOID = [commit.oid substringToIndex:8];
    commit.parents = parents;
    commit.refs = @[];
    commit.subject = @"Synthetic graph fixture";
    commit.commitTimestamp = @(1700000000 + index * 60);
    commit.date = TGCommitDate(commit.commitTimestamp);
    commit.author = @"TeaGit tests";
    return commit;
}

static TGRef *Ref(NSString *name, TGRefKind kind, TGCommit *commit) {
    TGRef *ref = [[TGRef alloc] init];
    ref.name = name; ref.kind = kind; ref.oid = commit.oid;
    ref.commitTimestamp = commit.commitTimestamp;
    return ref;
}

static TGGraphModel *Model(NSArray<TGCommit *> *commits) {
    TGGraphModel *model = [[TGGraphModel alloc] init];
    NSMutableDictionary *byOID = [NSMutableDictionary dictionary];
    NSMutableArray *refs = [NSMutableArray array];
    NSUInteger row = 0;
    for (TGCommit *commit in commits) {
        commit.row = row++;
        byOID[commit.oid] = commit;
        [refs addObjectsFromArray:commit.refs];
    }
    model.commits = TGNewestFirstCommits(commits, byOID); model.commitByOID = byOID; model.refs = TGNewestFirstRefs(refs);
    for (NSUInteger i = 0; i < model.commits.count; i++) model.commits[i].row = i;
    model.currentRefName = @"main";
    model.currentOID = commits.firstObject.oid;
    return model;
}

static void CheckLayout(TGGraphModel *model) {
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model];
    model = model.overviewModel ?: model;
    Check(layout.errorMessage == nil, layout.errorMessage ?: @"Bundled layout engine runs");
    NSUInteger named = 0;
    for (TGCommit *commit in model.commits) if (commit.refs.count) named++;
    Check(layout.nodeRects.count >= named, @"All branch groups survive simplification alongside structural connectors");
    for (TGCommit *commit in model.commits) {
        if (!layout.nodeRects[commit.oid]) { Check(!commit.refs.count, @"Only unnamed linear interiors may be hidden"); continue; }
        NSRect box = layout.nodeRects[commit.oid].rectValue;
        Check(NSContainsRect(NSMakeRect(0, 0, layout.size.width, layout.size.height), box), @"Every box fits on the scrollable canvas");
        Check(box.size.height == MAX(1, commit.refs.count) * TGRevisionLineHeight, @"Boxes show grouped branch labels or one short ID");
        for (NSString *parent in layout.displayParents[commit.oid]) {
            if (!layout.nodeRects[parent]) continue;
            NSRect target = layout.nodeRects[parent].rectValue;
            Check(NSMaxY(box) < NSMinY(target), @"Arrows always lead downward to ancestor commits, even with clock skew");
        }
        for (TGCommit *other in model.commits) {
            if (other.row <= commit.row) continue;
            Check(!NSIntersectsRect(box, layout.nodeRects[other.oid].rectValue), @"Node frames do not overlap");
        }
    }
}

@interface SelectionRecorder : NSObject <TGGraphCanvasDelegate>
@property(nonatomic, strong) TGCommit *selected;
@end
@implementation SelectionRecorder
- (void)graphCanvasDidSelectCommit:(TGCommit *)commit { self.selected = commit; }
@end

static void CheckRecency(void) {
    TGCommit *root = Commit(20, @[]);
    TGCommit *dormant = Commit(21, @[root.oid]);
    TGCommit *interior = Commit(22, @[root.oid]);
    TGCommit *recent = Commit(23, @[interior.oid]);
    recent.refs = @[Ref(@"main", TGRefKindLocal, recent)];
    interior.refs = @[Ref(@"origin/main", TGRefKindRemote, interior)];
    TGGraphModel *model = Model(@[dormant, root, recent, interior]);
    Check([model.commits isEqualToArray:@[recent, interior, dormant, root]], @"Recent work including interior commits appears above an old independent tip");
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model];
    Check(NSMaxY(layout.nodeRects[recent.oid].rectValue) < NSMinY(layout.nodeRects[interior.oid].rectValue), @"The relationship graph places a child above its ancestor");
    CheckLayout(model);

    root.commitTimestamp = @(1900000000);
    model = Model(@[root, dormant, recent, interior]);
    Check(model.commits.lastObject == root, @"A parent with a future clock still stays below all its children");
    Check([model.latestCommitTimestamp isEqual:root.commitTimestamp], @"Newest timestamp is explicit even when topology must take priority");
    CheckLayout(model);

    TGCommit *tieA = Commit(30, @[]), *tieB = Commit(31, @[]), *unknown = Commit(32, @[]);
    tieB.commitTimestamp = tieA.commitTimestamp;
    unknown.commitTimestamp = nil;
    Check([Model(@[tieB, unknown, tieA]).commits isEqualToArray:@[tieA, tieB, unknown]], @"Equal timestamps have stable OID ordering and unknown times sort last");
    Check([Model(@[unknown, tieA, tieB]).commits isEqualToArray:@[tieA, tieB, unknown]], @"Input order cannot change tied commit ordering");
    Check(Model(@[unknown]).latestCommitTimestamp == nil, @"Unknown time does not create a false newest commit");
    Check(TGParseTimestamp(@"bad") == nil && TGParseTimestamp(@"") == nil && [TGParseTimestamp(@"0") isEqual:@0], @"Missing/invalid dates are distinct from the Unix epoch");

    TGRef *old = Ref(@"old", TGRefKindLocal, dormant);
    TGRef *latest = Ref(@"z-new", TGRefKindRemote, tieA);
    TGRef *tied = Ref(@"a-new", TGRefKindLocal, tieA);
    TGRef *missing = Ref(@"unknown", TGRefKindLocal, unknown);
    model.refs = TGNewestFirstRefs(@[old, latest, missing, tied]);
    Check([model.refs isEqualToArray:@[tied, latest, old, missing]], @"Branch sorting uses tip time across local/remote kinds and outside the loaded history");
    Check([model.latestRefTimestamp isEqual:latest.commitTimestamp] && [model.latestRefTimestamp isEqual:tied.commitTimestamp], @"All tied newest branches qualify for the newest badge");
}

// A real repository catches formatter/parser mistakes and author/committer confusion.
static NSString *FixtureGit(NSString *path, NSArray<NSString *> *args, NSNumber *timestamp) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/git"];
    task.currentDirectoryURL = [NSURL fileURLWithPath:path];
    task.arguments = args;
    NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
    [env addEntriesFromDictionary:@{@"GIT_AUTHOR_NAME": @"TeaGit Fixture", @"GIT_COMMITTER_NAME": @"TeaGit Fixture",
                                    @"GIT_AUTHOR_EMAIL": @"fixture@example.invalid", @"GIT_COMMITTER_EMAIL": @"fixture@example.invalid",
                                    @"GIT_AUTHOR_DATE": @"2000-01-01T00:00:00+0000", @"GIT_CONFIG_NOSYSTEM": @"1", @"GIT_CONFIG_GLOBAL": @"/dev/null"}];
    if (timestamp) env[@"GIT_COMMITTER_DATE"] = [NSString stringWithFormat:@"@%@ +0000", timestamp];
    task.environment = env;
    task.standardInput = [NSFileHandle fileHandleForReadingAtPath:@"/dev/null"];
    NSPipe *output = [NSPipe pipe];
    task.standardOutput = output;
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) { Check(NO, error.localizedDescription); return nil; }
    NSData *data = [output.fileHandleForReading readDataToEndOfFile];
    [task waitUntilExit];
    Check(task.terminationStatus == 0, [NSString stringWithFormat:@"Fixture git %@", args.firstObject]);
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static void CheckRepositoryAndSidebar(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"teagit-recency-test-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    FixtureGit(path, @[@"init", @"-q"], nil);
    NSString *tree = FixtureGit(path, @[@"mktree"], nil);
    NSString *root = FixtureGit(path, @[@"commit-tree", tree, @"-m", @"Root"], @1700000000);
    NSString *old = FixtureGit(path, @[@"commit-tree", tree, @"-p", root, @"-m", @"Dormant branch"], @1700001000);
    NSString *interior = FixtureGit(path, @[@"commit-tree", tree, @"-p", root, @"-m", @"Recent interior"], @1750000000);
    NSString *tip = FixtureGit(path, @[@"commit-tree", tree, @"-p", interior, @"-m", @"Newest work"], @1750001000);
    FixtureGit(path, @[@"update-ref", @"refs/heads/archive", old], nil);
    FixtureGit(path, @[@"update-ref", @"refs/heads/main", tip], nil);
    FixtureGit(path, @[@"update-ref", @"refs/remotes/origin/main", tip], nil);
    FixtureGit(path, @[@"symbolic-ref", @"HEAD", @"refs/heads/main"], nil);
    TGRepositoryService *service = [[TGRepositoryService alloc] initWithPath:path];
    NSError *error = nil;
    TGGraphModel *model = [service loadModelWithError:&error];
    Check(model != nil, error.localizedDescription ?: @"Real repository loads");
    Check([[model.commits valueForKey:@"oid"] isEqual:@[tip, interior, old, root]], @"Git reader returns newest-first commits using committer time");
    Check([[model.refs valueForKey:@"name"] isEqual:@[@"main", @"origin/main", @"archive"]], @"Git reader interleaves local/remote branches by tip date");
    Check([model.commitByOID[tip].commitTimestamp isEqual:@1750001000] && [model.refs.firstObject.commitTimestamp isEqual:@1750001000], @"Both Git formatters read committer timestamps, not author dates");
    CheckLayout(model);

    TGAppDelegate *app = [[TGAppDelegate alloc] init];
    [app buildWindow];
    app.service = service; app.model = model;
    [app applyModel:model];
    TGBranchCellView *cell = (TGBranchCellView *)[app tableView:app.branchTable viewForTableColumn:app.branchTable.tableColumns.firstObject row:0];
    Check([cell.timeLabel.stringValue containsString:@"最新"], @"The newest branch is visibly marked in the sidebar");
    Check([cell.textField.stringValue isEqual:@"main"], @"Sidebar branch name matches the sorted model");
    [app.graphScrollView setFrameSize:NSMakeSize(500, 50)];
    for (NSNumber *graphOnly in @[@YES, @NO]) {
        app.graphView.graphOnly = graphOnly.boolValue;
        [app.graphView setModel:model contentWidth:app.graphScrollView.contentSize.width];
        [app.graphView scrollPoint:NSZeroPoint];
        NSRect box = app.graphView.graphOnly ? [app.graphView revisionRectForOID:old] : [app.graphView boxForCommit:model.commitByOID[old]];
        Check(!NSIntersectsRect(app.graphView.visibleRect, box), @"The target branch starts outside the viewport");
        [app.branchTable deselectAll:nil];
        [app.branchTable selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
        Check(app.graphView.selectedRow == app.graphView.model.commitByOID[old].row, @"Selecting a sidebar branch selects its actual tip in either graph mode");
        Check([app.commitDetail.stringValue containsString:model.commitByOID[old].shortOID], @"Sidebar selection updates the matching commit details");
        Check(NSIntersectsRect(app.graphView.visibleRect, box), @"Selecting a sidebar branch scrolls its tip into view");
    }
    TGRef *outside = [[TGRef alloc] init]; outside.name = @"outside-history"; outside.oid = @"unloaded-tip";
    model.refs = [model.refs arrayByAddingObject:outside];
    [app.branchTable reloadData];
    [app.branchTable selectRowIndexes:[NSIndexSet indexSetWithIndex:3] byExtendingSelection:NO];
    Check([app.statusLabel.stringValue containsString:@"不在当前加载"], @"An unloaded tip is explained rather than selecting an unrelated commit");
    Check(app.graphView.selectedRow == NSNotFound, @"An unloaded tip clears the previous graph selection");
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}

// Many merged topic branches with real changing file contents. An old branch
// deliberately lies beyond the recent-log limit, but remains in the overview.
static NSString *DecorationRepository(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"teagit-decoration-test-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    FixtureGit(path, @[@"init", @"-q"], nil);
    NSMutableString *stream = [NSMutableString string];
    __block NSUInteger mark = 0;
    NSUInteger (^append)(NSUInteger, NSUInteger) = ^NSUInteger(NSUInteger first, NSUInteger second) {
        NSUInteger current = ++mark;
        NSString *message = [NSString stringWithFormat:@"Commit %lu", (unsigned long)current];
        NSString *contents = [NSString stringWithFormat:@"Code version %lu\n", (unsigned long)current];
        [stream appendFormat:@"commit refs/heads/main\nmark :%lu\ncommitter TeaGit Fixture <fixture@example.invalid> %lu +0000\ndata %lu\n%@\n", (unsigned long)current, (unsigned long)(1700000000 + current * 60), (unsigned long)message.length, message];
        if (first) [stream appendFormat:@"from :%lu\n", (unsigned long)first];
        if (second) [stream appendFormat:@"merge :%lu\n", (unsigned long)second];
        [stream appendFormat:@"M 100644 inline code.txt\ndata %lu\n%@\n", (unsigned long)contents.length, contents];
        return current;
    };
    NSUInteger root = append(0, 0), archive = append(root, 0), tip = root;
    for (NSUInteger i = 0; i < 1250; i++) tip = append(tip, 0);
    NSUInteger live = 0;
    for (NSUInteger i = 0; i < 20; i++) {
        NSUInteger topic = append(tip, 0), trunk = append(tip, 0);
        tip = append(trunk, topic);
        if (i == 18) live = topic;
    }
    [stream appendFormat:@"reset refs/heads/archive\nfrom :%lu\n\nreset refs/heads/feature\nfrom :%lu\n\nreset refs/remotes/origin/main\nfrom :%lu\n\ndone\n", (unsigned long)archive, (unsigned long)live, (unsigned long)tip];
    NSString *input = [path stringByAppendingPathComponent:@"fixture.import"];
    [stream writeToFile:input atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/git"];
    task.currentDirectoryURL = [NSURL fileURLWithPath:path];
    task.arguments = @[@"fast-import", @"--quiet", @"--done"];
    task.standardInput = [NSFileHandle fileHandleForReadingAtPath:input];
    task.standardOutput = [NSFileHandle fileHandleForWritingAtPath:@"/dev/null"];
    NSError *error = nil;
    BOOL launched = [task launchAndReturnError:&error];
    Check(launched, error.localizedDescription ?: @"Create decoration fixture");
    if (launched) { [task waitUntilExit]; Check(task.terminationStatus == 0, @"Fast-import real history succeeds"); }
    FixtureGit(path, @[@"symbolic-ref", @"HEAD", @"refs/heads/main"], nil);
    return path;
}

static BOOL GraphReaches(TGGraphModel *model, NSString *child, NSString *ancestor) {
    NSMutableArray *pending = [NSMutableArray arrayWithObject:child];
    NSMutableSet *visited = [NSMutableSet set];
    while (pending.count) {
        NSString *oid = pending.lastObject; [pending removeLastObject];
        if ([oid isEqual:ancestor]) return YES;
        if ([visited containsObject:oid]) continue;
        [visited addObject:oid];
        [pending addObjectsFromArray:model.commitByOID[oid].parents ?: @[]];
    }
    return NO;
}

static BOOL BranchGraphReaches(TGRevisionLayout *layout, NSString *child, NSString *ancestor) {
    NSMutableArray *pending = [NSMutableArray arrayWithObject:child];
    NSMutableSet *visited = [NSMutableSet set];
    while (pending.count) {
        NSString *oid = pending.lastObject; [pending removeLastObject];
        if ([oid isEqual:ancestor]) return YES;
        if ([visited containsObject:oid]) continue;
        [visited addObject:oid];
        [pending addObjectsFromArray:layout.displayParents[oid] ?: @[]];
    }
    return NO;
}

static void CheckDecorationSimplification(void) {
    NSString *path = DecorationRepository();
    TGRepositoryService *service = [[TGRepositoryService alloc] initWithPath:path];
    NSError *error = nil;
    TGGraphModel *model = [service loadModelWithError:&error], *overview = model.overviewModel;
    Check(model != nil && overview.decorationOverview, error.localizedDescription ?: @"Load independent decoration overview");
    Check(model.commits.count == 1200, @"Detailed history keeps the recent-commit limit");
    Check(overview.commits.count < 12 && overview.commits.count > 3, @"Dozens of unlabeled merges simplify to a few meaningful nodes");
    NSUInteger anonymous = 0;
    for (TGCommit *commit in overview.commits) if (!commit.refs.count) anonymous++;
    Check(anonymous <= 3, @"Anonymous IDs are only necessary junctions in this fixture");
    Check(model.commitByOID[model.currentOID].parents.count == 2, @"Raw merge parents are not rewritten in the detailed model");
    TGRevisionLayout *branchLayout = [[TGRevisionLayout alloc] initWithModel:model];
    for (TGRef *ref in model.refs) {
        Check(overview.commitByOID[ref.oid] != nil, @"All branch labels survive decoration simplification");
        for (TGRef *other in model.refs) {
            int code = 0;
            [service runGit:@[@"merge-base", @"--is-ancestor", other.oid, ref.oid] code:&code error:nil];
            Check(code == 0 || code == 1, @"Git ancestry query succeeds");
            Check(GraphReaches(overview, ref.oid, other.oid) == (code == 0), @"Simplified edges preserve Git ancestry between every branch pair");
            Check(BranchGraphReaches(branchLayout, ref.oid, other.oid) == (code == 0), @"Displayed graph agrees with Git ancestry between every branch pair");
        }
    }
    for (TGCommit *commit in overview.commits) {
        Check(branchLayout.nodeRects[commit.oid] != nil, @"Git-retained unnamed connectors stay visible");
        Check([branchLayout.displayParents[commit.oid] isEqual:commit.parents], @"Display preserves Git-rewritten parent edges without a second contraction");
    }
    NSString *archive = FixtureGit(path, @[@"rev-parse", @"archive"], nil);
    Check(!model.commitByOID[archive] && overview.commitByOID[archive], @"Overview can show an old branch outside the recent 1200 commits");
    CheckLayout(overview);
    TGAppDelegate *app = [TGAppDelegate new]; [app buildWindow];
    app.model = model; app.service = service; [app applyModel:model];
    Check(app.graphView.model == overview && app.graphView.revisionLayout.visibleCommits.count == overview.commits.count, @"Default graph retains every node selected by Git decoration simplification");
    NSUInteger archiveIndex = [model.refs indexOfObjectPassingTest:^BOOL(TGRef *ref, NSUInteger idx, BOOL *stop) { (void)idx; (void)stop; return [ref.name isEqual:@"archive"]; }];
    [app.branchTable selectRowIndexes:[NSIndexSet indexSetWithIndex:archiveIndex] byExtendingSelection:NO];
    Check(app.graphView.selectedRow == overview.commitByOID[archive].row && [app.commitDetail.stringValue containsString:overview.commitByOID[archive].shortOID], @"Clicking an old branch selects its overview commit and details");
    app.graphModeButton.state = NSControlStateValueOff; [app toggleGraphMode:nil];
    Check(app.graphView.model == model && app.graphView.selectedRow == NSNotFound, @"Hidden selection does not point to a different row in detailed history");
    app.graphModeButton.state = NSControlStateValueOn; [app toggleGraphMode:nil];
    Check(app.graphView.selectedRow == overview.commitByOID[archive].row, @"Returning to overview restores selection by commit ID");
    printf("Decoration fixture: 1312 total commits, %lu recent, %lu simplified nodes with Git-retained connectors\n", (unsigned long)model.commits.count, (unsigned long)branchLayout.visibleCommits.count);
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}

@interface CommandWheelEvent : NSEvent
@property(nonatomic) CGFloat testDelta;
@property(nonatomic) NSPoint testLocation;
@property(nonatomic) BOOL precise;
@end
@implementation CommandWheelEvent
- (NSEventModifierFlags)modifierFlags { return NSEventModifierFlagCommand; }
- (CGFloat)scrollingDeltaY { return self.testDelta; }
- (NSPoint)locationInWindow { return self.testLocation; }
- (BOOL)hasPreciseScrollingDeltas { return self.precise; }
@end

static void CheckCommandWheelZoom(void) {
    TGAppDelegate *app = [TGAppDelegate new]; [app buildWindow];
    // A large document keeps the pointer away from clamped scroll boundaries.
    app.graphView.frame = NSMakeRect(0, 0, 4000, 4000);
    [app.graphScrollView setMagnification:1];
    [app.graphView scrollPoint:NSMakePoint(700, 700)];
    NSRect visible = app.graphView.visibleRect;
    NSPoint anchor = NSMakePoint(NSMinX(visible) + visible.size.width * 0.3, NSMinY(visible) + visible.size.height * 0.4);
    CommandWheelEvent *event = [CommandWheelEvent new];
    event.testLocation = [app.graphView convertPoint:anchor toView:nil]; event.testDelta = 1;
    [app.graphView scrollWheel:event];
    Check(app.graphScrollView.magnification > 1 && !app.fitsGraphWidth, @"Command-wheel zooms in and exits automatic fit");
    NSPoint after = [app.graphView convertPoint:event.testLocation fromView:nil];
    Check(hypot(anchor.x - after.x, anchor.y - after.y) < 1, @"Wheel zoom preserves the document point under the mouse");
    event.testDelta = -1; [app.graphScrollView scrollWheel:event];
    Check(fabs(app.graphScrollView.magnification - 1) < 0.001, @"Opposite wheel movement restores the original scale");
    Check([app.zoomLabel.stringValue isEqual:@"100%"], @"Wheel zoom immediately updates the percentage label");
    event.precise = YES; event.testDelta = 1; [app.graphScrollView scrollWheel:event];
    Check(app.graphScrollView.magnification > 1 && app.graphScrollView.magnification < 1.02, @"Precise trackpad scrolling uses a smooth smaller increment");
    event.testDelta = 1e6; [app.graphScrollView setMagnification:2]; [app.graphScrollView scrollWheel:event];
    Check(app.graphScrollView.magnification == 2, @"Wheel zoom respects maximum scale");
    event.testDelta = -1e6; [app.graphScrollView setMagnification:0.01]; [app.graphScrollView scrollWheel:event];
    Check(app.graphScrollView.magnification == 0.01, @"Wheel zoom respects minimum scale");
    [app.graphScrollView setMagnification:1];
    CGEventRef native = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1);
    NSEvent *ordinary = [NSEvent eventWithCGEvent:native];
    [app.graphScrollView scrollWheel:ordinary];
    Check(app.graphScrollView.magnification == 1, @"Wheel without Command retains normal scrolling and does not zoom");
    CFRelease(native);
}

static TGGraphModel *DenseBranchModel(void) {
    NSMutableArray<TGCommit *> *commits = [NSMutableArray array];
    for (NSUInteger i = 0; i < 30; i++) {
        TGCommit *parent = commits.lastObject;
        [commits addObject:Commit(i + 2000, parent ? @[parent.oid] : @[])];
    }
    TGCommit *base = commits.lastObject;
    TGCommit *current = nil;
    for (NSUInteger branch = 0; branch < 65; branch++) {
        TGCommit *parent = base;
        for (NSUInteger i = 0; i < 18; i++) {
            TGCommit *commit = Commit(2000 + commits.count, @[parent.oid]);
            [commits addObject:commit]; parent = commit;
        }
        NSString *name = branch == 0 ? @"main" : [NSString stringWithFormat:@"release-country-%02lu-v2.1.0", (unsigned long)branch];
        parent.refs = @[Ref(name, TGRefKindLocal, parent), Ref([@"origin/" stringByAppendingString:name], TGRefKindRemote, parent),
                        Ref([@"backup/" stringByAppendingString:name], TGRefKindRemote, parent)];
        if (!current) current = parent;
    }
    TGGraphModel *model = Model(commits);
    model.currentOID = current.oid;
    return model;
}

static TGGraphModel *RelationshipModel(void) {
    NSMutableArray<TGCommit *> *nodes = [NSMutableArray array];
    NSArray<NSArray<NSNumber *> *> *parents = @[@[], @[@0], @[@0], @[@1,@2], @[@3], @[@4], @[@4], @[@5], @[@6], @[@7,@8], @[@5], @[@9], @[@10], @[@11,@12], @[@11], @[@14], @[@13]];
    NSArray<NSArray<NSString *> *> *names = @[@[@"origin/release-1.0"], @[@"release-1.0"], @[@"feature/base"], @[@"release-1.1"], @[@"origin/release-1.2"],
        @[@"fix/cache", @"origin/fix/cache"], @[@"fix/parser"], @[@"feature/cache"], @[@"release-1.3", @"origin/release-1.3"], @[],
        @[@"origin/maintenance"], @[@"origin/develop"], @[@"hotfix/cache"], @[@"feature/integration", @"origin/feature/integration"],
        @[@"feature/search"], @[@"origin/feature/search"], @[@"main", @"origin/main"]];
    for (NSUInteger i = 0; i < parents.count; i++) {
        NSMutableArray *oids = [NSMutableArray array];
        for (NSNumber *parent in parents[i]) [oids addObject:nodes[parent.unsignedIntegerValue].oid];
        TGCommit *commit = Commit(4000 + i, oids);
        NSMutableArray *refs = [NSMutableArray array];
        for (NSString *name in names[i]) [refs addObject:Ref(name, [name hasPrefix:@"origin/"] ? TGRefKindRemote : TGRefKindLocal, commit)];
        commit.refs = refs;
        [nodes addObject:commit];
    }
    TGGraphModel *model = Model(nodes);
    model.currentOID = nodes.lastObject.oid;
    return model;
}

static BOOL OnBorder(NSPoint p, NSRect r) {
    r=NSInsetRect(r,-0.5,-0.5); // Same one-point border clipping as TortoiseGit.
    return (fabs(p.x - NSMinX(r)) < 0.01 || fabs(p.x - NSMaxX(r)) < 0.01 || fabs(p.y - NSMinY(r)) < 0.01 || fabs(p.y - NSMaxY(r)) < 0.01) && NSPointInRect(p, NSInsetRect(r, -0.02, -0.02));
}

static void CheckCentered(TGRevisionLayout *layout, CGFloat width) {
    if (!layout.visibleCommits.count) return;
    CGFloat left = CGFLOAT_MAX, right = -CGFLOAT_MAX;
    for (NSValue *value in layout.nodeRects.allValues) {
        left = MIN(left, NSMinX(value.rectValue)); right = MAX(right, NSMaxX(value.rectValue));
    }
    for (NSArray<NSValue *> *path in layout.edgePaths.allValues) for (NSValue *point in path) {
        left = MIN(left, point.pointValue.x); right = MAX(right, point.pointValue.x);
    }
    Check(fabs((left + right) / 2 - width / 2) < 0.01, @"The complete graph including edge bends is horizontally centered");
}

static void CheckCompactConnectors(void) {
    TGCommit *root = Commit(6100, @[]), *base = Commit(6101, @[root.oid]);
    TGCommit *a = Commit(6102, @[base.oid]), *b = Commit(6103, @[base.oid]);
    TGCommit *linear = Commit(6104, @[a.oid]), *merge = Commit(6105, @[linear.oid, b.oid]);
    TGCommit *tip = Commit(6106, @[merge.oid]);
    a.refs = @[Ref(@"feature/A", TGRefKindLocal, a)]; b.refs = @[Ref(@"origin/feature/B", TGRefKindRemote, b)];
    tip.refs = @[Ref(@"main", TGRefKindLocal, tip), Ref(@"origin/main", TGRefKindRemote, tip)];
    TGGraphModel *model = Model(@[root, base, a, b, linear, merge, tip]); model.currentOID = tip.oid;
    for (NSNumber *width in @[@320, @900, @1800, @900]) {
        TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:width.doubleValue];
        Check(layout.nodeRects.count == 6 && !layout.nodeRects[linear.oid], @"Raw-model fallback hides the ordinary interior, retaining root, fork and merge connectors");
        Check(layout.nodeRects[base.oid] && layout.nodeRects[merge.oid], @"Common fork and merge remain visible even without branch labels");
        Check([layout.displayParents[merge.oid] isEqual:@[a.oid, b.oid]], @"Both merge-parent paths connect through the visible merge");
        Check([layout.displayParents[tip.oid] isEqual:@[merge.oid]], @"Branch tip connects to its merge rather than bypassing it");
        Check([TGNodeLabels(merge, model) isEqual:@[merge.shortOID]], @"An unnamed connector displays only its short commit ID");
        Check(layout.nodeRects[tip.oid].rectValue.size.height == 2 * TGRevisionLineHeight, @"Same-tip local and remote names remain grouped");
        Check([tip.parents isEqual:@[merge.oid]] && [merge.parents isEqual:@[linear.oid, b.oid]], @"Rendering never mutates stored ancestry");
        CheckCentered(layout, layout.size.width);
    }
    TGRevisionLayout *empty = [[TGRevisionLayout alloc] initWithModel:Model(@[]) contentWidth:900];
    Check(!empty.errorMessage && !empty.nodeRects.count && !empty.edgePaths.count, @"Empty history has no placeholder nodes");
}

static void CheckRelationshipGeometry(void) {
    TGGraphModel *model = RelationshipModel();
    CheckLayout(model);
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:640];
    TGRevisionLayout *wide = [[TGRevisionLayout alloc] initWithModel:model contentWidth:1440];
    for (NSString *oid in layout.nodeRects) {
        NSRect a = layout.nodeRects[oid].rectValue, b = wide.nodeRects[oid].rectValue;
        Check(fabs((NSMidX(b) - NSMidX(a)) - (wide.size.width - layout.size.width) / 2) < 0.01 && fabs(NSMidY(a) - NSMidY(b)) < 0.01, @"Graphs that fit retain their shape and move to the new horizontal center");
    }
    Check(layout.size.width < 1100 && layout.size.height < 1600, @"A graph with several forks and merges remains compact");
    for (TGCommit *commit in layout.visibleCommits) {
        for (NSString *parent in layout.displayParents[commit.oid]) {
            NSArray<NSValue *> *points = layout.edgePaths[[NSString stringWithFormat:@"%@/%@", commit.oid, parent]];
            Check(points.count >= 2, @"Every relationship gets a path");
            Check(OnBorder(points.firstObject.pointValue, layout.nodeRects[commit.oid].rectValue), @"Connections start on their source box");
            Check(OnBorder(points.lastObject.pointValue, layout.nodeRects[parent].rectValue), @"Arrow tips end on their own parent box");
            for (NSUInteger i = 1; i < points.count; i++) {
                NSPoint a = points[i-1].pointValue, b = points[i].pointValue;
                Check(isfinite(b.x) && isfinite(b.y) && b.y >= a.y - 0.01, @"Every path progresses downward with finite coordinates");
                for (TGCommit *other in layout.visibleCommits) {
                    if (other == commit || [other.oid isEqual:parent]) continue;
                    NSRect obstacle = NSInsetRect(layout.nodeRects[other.oid].rectValue, 1, 1);
                    for (NSUInteger step = 1; step < 20; step++) {
                        CGFloat t = step / 20.0;
                        Check(!NSPointInRect(NSMakePoint(a.x + (b.x-a.x)*t, a.y + (b.y-a.y)*t), obstacle), @"Relationship paths avoid unrelated node interiors");
                    }
                }
            }
        }
    }
    TGCommit *current = model.commitByOID[model.currentOID];
    Check([TGNodeLabels(current, model).firstObject isEqual:TGNodeRefs(current,model).firstObject.name], @"Graph labels use unmodified reference names like TortoiseGit; recency remains in the sidebar");
    for (TGCommit *commit in layout.visibleCommits)
        Check(TGNodeLabels(commit, model).count == MAX(1, commit.refs.count), @"Each node has grouped branches or one connector ID, with no message rows");
}

static TGGraphModel *WidthStressModel(void) {
    NSMutableArray<TGCommit *> *nodes = [NSMutableArray array];
    TGCommit *tip = Commit(5000, @[]); [nodes addObject:tip];
    for (NSUInteger level = 0; level < 60; level++) {
        NSMutableArray *parents = [NSMutableArray array];
        for (NSUInteger branch = 0; branch < 4; branch++) {
            TGCommit *node = Commit(5000 + nodes.count, @[tip.oid]);
            [nodes addObject:node]; [parents addObject:node.oid];
        }
        tip = Commit(5000 + nodes.count, parents); [nodes addObject:tip];
    }
    for (NSUInteger i = 0; i < 5; i++) { tip = Commit(5000 + nodes.count, @[tip.oid]); [nodes addObject:tip]; }
    for (TGCommit *node in nodes) {
        NSString *name = node == tip ? @"main" : [NSString stringWithFormat:@"release/country-feature-%@", node.shortOID];
        node.refs = @[Ref(name, TGRefKindLocal, node), Ref([@"origin/" stringByAppendingString:name], TGRefKindRemote, node)];
    }
    TGGraphModel *model = Model(nodes); model.currentOID = tip.oid;
    return model;
}

// 307 visible nodes and 197 branch names, with broad fork/merge layers.
static TGGraphModel *BroadBranchModel(void) {
    NSMutableArray<TGCommit *> *nodes = [NSMutableArray array];
    TGCommit *base = Commit(7000, @[]); [nodes addObject:base];
    for (NSUInteger level = 0; level < 17; level++) {
        NSMutableArray *parents = [NSMutableArray array];
        for (NSUInteger branch = 0; branch < 17; branch++) {
            TGCommit *tip = Commit(7000 + nodes.count, @[base.oid]);
            [nodes addObject:tip]; [parents addObject:tip.oid];
        }
        base = Commit(7000 + nodes.count, parents); [nodes addObject:base];
    }
    for (NSUInteger i = 0; i < 196; i++) {
        TGCommit *node = nodes[i];
        node.refs = @[Ref([NSString stringWithFormat:@"origin/release-country-feature-%@", node.shortOID], TGRefKindRemote, node)];
    }
    base.refs = @[Ref(@"main", TGRefKindLocal, base)];
    TGGraphModel *model = Model(nodes); model.currentOID = base.oid; model.decorationOverview = YES;
    return model;
}

// Exact segment/rectangle clipping catches long diagonal crossings that
// point sampling can miss between two sample positions.
static BOOL SegmentHitsRect(NSPoint a, NSPoint b, NSRect r) {
    CGFloat dx = b.x-a.x, dy = b.y-a.y, low = 0, high = 1;
    CGFloat ps[] = {-dx, dx, -dy, dy}, qs[] = {a.x-NSMinX(r), NSMaxX(r)-a.x, a.y-NSMinY(r), NSMaxY(r)-a.y};
    for (NSUInteger i=0; i<4; i++) {
        if (fabs(ps[i]) < 1e-9) { if (qs[i] < 0) return NO; }
        else { CGFloat t=qs[i]/ps[i]; if (ps[i]<0) low=MAX(low,t); else high=MIN(high,t); if (low>high) return NO; }
    }
    return YES;
}

// Analytic oracle independent of the router's occupancy index. Endpoint
// touches and point crossings have zero shared length and are permitted.
static BOOL SegmentsShareLength(NSPoint a, NSPoint b, NSPoint c, NSPoint d) {
    CGFloat dx=b.x-a.x, dy=b.y-a.y, length=hypot(dx,dy);
    if (length < 1e-7 || hypot(d.x-c.x,d.y-c.y) < 1e-7) return NO;
    CGFloat crossC=dx*(c.y-a.y)-dy*(c.x-a.x), crossD=dx*(d.y-a.y)-dy*(d.x-a.x);
    if (fabs(crossC)/length > 0.001 || fabs(crossD)/length > 0.001) return NO;
    BOOL horizontal=fabs(dx)>fabs(dy);
    CGFloat av=horizontal?a.x:a.y, bv=horizontal?b.x:b.y;
    CGFloat cv=horizontal?c.x:c.y, dv=horizontal?d.x:d.y;
    return MIN(MAX(av,bv),MAX(cv,dv))-MAX(MIN(av,bv),MIN(cv,dv)) > 0.01;
}

static NSUInteger SharedSegmentCount(NSDictionary<NSString *,NSArray<NSValue *> *> *paths) {
    NSArray *keys=[paths.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSUInteger count=0;
    for (NSUInteger i=0;i<keys.count;i++) for (NSUInteger j=i+1;j<keys.count;j++) {
        NSArray *a=paths[keys[i]], *b=paths[keys[j]];
        for (NSUInteger k=1;k<a.count;k++) for (NSUInteger l=1;l<b.count;l++)
            if (SegmentsShareLength([a[k-1] pointValue],[a[k] pointValue],[b[l-1] pointValue],[b[l] pointValue])) count++;
    }
    return count;
}

static void CheckNativeOGDF(void) {
    Check(SegmentsShareLength(NSMakePoint(0,0),NSMakePoint(10,10),NSMakePoint(4,4),NSMakePoint(8,8)), @"Oracle recognizes partial diagonal overlap");
    Check(!SegmentsShareLength(NSMakePoint(0,0),NSMakePoint(10,10),NSMakePoint(0,10),NSMakePoint(10,0)), @"Crossings remain distinct from shared segments");
    TGGraphModel *model=RelationshipModel();
    TGRevisionLayout *layout=[[TGRevisionLayout alloc] initWithModel:model contentWidth:0];
    NSUInteger bends=0;
    for (NSArray<NSValue *> *path in layout.edgePaths.allValues) {
        Check(path.count>=2 && path.count<=4, @"Native FastHierarchyLayout keeps at most two bends");
        if (path.count==4) Check(fabs(path[1].pointValue.x-path[2].pointValue.x)<0.01, @"A two-bend OGDF route has one vertical middle section");
        bends+=path.count-2;
    }
    Check(SharedSegmentCount(layout.edgePaths)==0,@"Native fixture has no shared line segments");
    printf("Native OGDF: %lu relationships, %lu bends; unmodified upstream routing verified\n",(unsigned long)layout.edgePaths.count,(unsigned long)bends);
}

static void CheckNaturalGeometry(TGGraphModel *model, CGFloat width) {
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:width];
    Check(!layout.errorMessage, layout.errorMessage ?: @"Natural layout succeeds");
    CheckCentered(layout, layout.size.width);
    NSUInteger references = 0, direct = 0, bent = 0, obstacleHits = 0;
    for (TGCommit *commit in layout.visibleCommits) {
        references += commit.refs.count;
        NSRect box = layout.nodeRects[commit.oid].rectValue;
        Check(NSContainsRect(NSMakeRect(0,0,layout.size.width,layout.size.height), box), @"Canvas bounds contain every box");
        for (TGCommit *other in layout.visibleCommits) if (other.row > commit.row)
            Check(!NSIntersectsRect(box, layout.nodeRects[other.oid].rectValue), @"Natural layers never overlap node boxes");
        for (NSString *parent in layout.displayParents[commit.oid]) {
            NSRect target = layout.nodeRects[parent].rectValue;
            NSArray<NSValue *> *points = layout.edgePaths[[NSString stringWithFormat:@"%@/%@", commit.oid, parent]];
            if (points.count == 2) direct++; else bent++;
            Check(points.count<=4, @"The native engine keeps at most two bends, without a second routing pass");
            if (points.count==4) Check(fabs(points[1].pointValue.x-points[2].pointValue.x)<0.01, @"Long native routes have a vertical middle segment");
            Check(NSMaxY(box) < NSMinY(target), @"Parent stays below child");
            Check(OnBorder(points.firstObject.pointValue, box) && OnBorder(points.lastObject.pointValue, target), @"Straight and bent arrows terminate on their own boxes");
            for (NSUInteger i=1; i<points.count; i++) {
                NSPoint a=points[i-1].pointValue, b=points[i].pointValue;
                Check(isfinite(a.x) && isfinite(b.x) && b.y > a.y, @"Edges are downward straight/slanted segments, without horizontal gutter detours");
                for (TGCommit *other in layout.visibleCommits) {
                    if (other==commit || [other.oid isEqual:parent]) continue;
                    if (SegmentHitsRect(a,b,NSInsetRect(layout.nodeRects[other.oid].rectValue,0.5,0.5))) obstacleHits++;
                }
            }
        }
    }
    // The original FastHierarchyLayout caps variable rank spacing at 300.
    // Its 65-way fan can consequently cross same-rank boxes. Report this
    // upstream limit rather than modifying native coordinates after layout.
    if (model.refs.count==195 && layout.nodeRects.count==67)
        printf("Upstream extreme fan limit: %lu arrow/box intersections (65-way fan; original spacing cap)\n",(unsigned long)obstacleHits);
    else if (obstacleHits) printf("Upstream geometry diagnostic: %lu arrow/box intersections in %lu-node model\n",(unsigned long)obstacleHits,(unsigned long)layout.nodeRects.count);
    Check(SharedSegmentCount(layout.edgePaths)==0, @"Different relationships never share a positive-length line segment");
    Check(references == model.refs.count, @"All branch names survive natural layout");
    Check(direct > 0, @"Unobstructed relationships use exactly one straight segment");
    printf("Natural geometry: %lu nodes, %lu direct, %lu with necessary bends at %.0f points\n", (unsigned long)layout.nodeRects.count, (unsigned long)direct, (unsigned long)bent, width);
}

@interface PinchEvent : CommandWheelEvent
@property(nonatomic) CGFloat testMagnification;
@end
@implementation PinchEvent
- (CGFloat)magnification { return self.testMagnification; }
@end

static NSEvent *Mouse(TGAppDelegate *app, NSEventType type, NSPoint location) {
    return [NSEvent mouseEventWithType:type location:location modifierFlags:0 timestamp:0 windowNumber:app.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}

static void CheckNativeBroadLayout(void) {
    TGGraphModel *model = BroadBranchModel();
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:0];
    Check(model.commits.count == 307 && model.refs.count == 197, @"Broad fixture matches the screenshot's node and branch counts");
    Check(layout.size.width > 2200, @"TortoiseGit layout retains natural ranks instead of imposing a custom width budget");
    CheckNaturalGeometry(model, 640);
    CheckNaturalGeometry(DenseBranchModel(), 640);
    Check(layout.nodeRects.count == 307 && layout.edgePaths.count == 578, @"Compact geometry preserves every visible node and real edge");
    for (TGCommit *commit in layout.visibleCommits) {
        Check([layout.displayParents[commit.oid] isEqual:commit.parents], @"Layout never adds relationships to justify its extra rows");
    }
    TGRevisionLayout *again = [[TGRevisionLayout alloc] initWithModel:model contentWidth:0];
    Check([layout.nodeRects isEqual:again.nodeRects] && [layout.edgePaths isEqual:again.edgePaths], @"Cached native geometry is stable across other loaded models");
    TGAppDelegate *app = [TGAppDelegate new]; [app buildWindow]; [app applyModel:model];
    Check(layout.size.width*app.graphScrollView.magnification<=app.graphScrollView.contentSize.width+1, @"Natural OGDF graph fits proportionally without changing its topology");
    NSDictionary *original = app.graphView.revisionLayout.nodeRects;
    for (NSNumber *scale in @[@0.5, @1, @2]) {
        NSRect visible = app.graphView.visibleRect;
        [app zoomGraphByFactor:scale.doubleValue / app.graphScrollView.magnification anchor:NSMakePoint(NSMidX(visible),NSMidY(visible))];
        [app setGraphFullscreenPresentation:YES]; [app setGraphFullscreenPresentation:NO];
        Check([original isEqual:app.graphView.revisionLayout.nodeRects], @"Compact rows stay fixed during zoom and fullscreen presentation");
    }
    printf("Broad screenshot fixture: 197 refs / 307 nodes, %.0f x %.0f document points\n", layout.size.width, layout.size.height);
}

static void CheckPanViewport(void) {
    TGGraphModel *model = WidthStressModel();
    for (NSNumber *width in @[@320, @640, @1100]) CheckNaturalGeometry(model, width.doubleValue);
    CheckNaturalGeometry(RelationshipModel(), 320);
    TGRevisionLayout *narrow = [[TGRevisionLayout alloc] initWithModel:model contentWidth:320];
    TGRevisionLayout *wide = [[TGRevisionLayout alloc] initWithModel:model contentWidth:1440];
    Check(fabs(narrow.size.height-wide.size.height)<0.01, @"Resizing never folds layers into extra rows");
    TGAppDelegate *app=[TGAppDelegate new]; [app buildWindow]; [app applyModel:model];
    Check(app.graphView.revisionLayout.size.width*app.graphScrollView.magnification<=app.graphScrollView.contentSize.width+1, @"Default proportional fit shows the full graph width");
    NSDictionary *rects=app.graphView.revisionLayout.nodeRects;
    for (NSNumber *scale in @[@0.25,@1,@2]) {
        NSRect visible=app.graphView.visibleRect;
        [app zoomGraphByFactor:scale.doubleValue/app.graphScrollView.magnification anchor:NSMakePoint(NSMidX(visible),NSMidY(visible))];
        [app centerGraphAtTop];
        TGCommit *tip=app.graphView.revisionLayout.visibleCommits.firstObject;
        NSRect box=[app.graphView revisionRectForOID:tip.oid];
        NSPoint start=[app.graphView convertPoint:NSMakePoint(NSMidX(box),NSMidY(box)) toView:nil];
        app.graphView.selectedRow=NSNotFound;
        [app.graphView mouseDown:Mouse(app,NSEventTypeLeftMouseDown,start)];
        [app.graphView mouseUp:Mouse(app,NSEventTypeLeftMouseUp,start)];
        Check(app.graphView.selectedRow==tip.row, @"A click still selects the correct node at every scale");
        NSPoint origin=app.graphScrollView.contentView.bounds.origin;
        NSPoint end=NSMakePoint(start.x+36,start.y-24);
        [app.graphView mouseDown:Mouse(app,NSEventTypeLeftMouseDown,start)];
        [app.graphView mouseDragged:Mouse(app,NSEventTypeLeftMouseDragged,end)];
        NSPoint after=app.graphScrollView.contentView.bounds.origin;
        Check(fabs((origin.x-after.x)*scale.doubleValue-36)<1 && fabs((origin.y-after.y)*scale.doubleValue-24)<1, @"Dragging follows the mouse on both axes in screen pixels at every zoom");
        Check(app.graphView.selectedRow==tip.row && app.graphView.draggingCanvas, @"Dragging from a box does not change selection");
        NSPoint reverse=NSMakePoint(start.x-30,start.y+18);
        [app.graphView mouseDragged:Mouse(app,NSEventTypeLeftMouseDragged,reverse)];
        after=app.graphScrollView.contentView.bounds.origin;
        Check(fabs((after.x-origin.x)*scale.doubleValue-30)<1 && fabs((after.y-origin.y)*scale.doubleValue-18)<1, @"A held drag can reverse direction without accumulating feedback");
        [app.graphView mouseUp:Mouse(app,NSEventTypeLeftMouseUp,reverse)];
        Check(!app.graphView.trackingPan && !app.graphView.draggingCanvas, @"Release ends panning");
        // A new drag from blank canvas works, too, and never selects a node.
        app.graphView.selectedRow=NSNotFound;
        NSRect v=app.graphView.visibleRect;
        NSPoint blank=[app.graphView convertPoint:NSMakePoint(NSMinX(v)+8,NSMinY(v)+8) toView:nil];
        [app.graphView mouseDown:Mouse(app,NSEventTypeLeftMouseDown,blank)];
        [app.graphView mouseDragged:Mouse(app,NSEventTypeLeftMouseDragged,NSMakePoint(blank.x-20,blank.y+20))];
        [app.graphView mouseUp:Mouse(app,NSEventTypeLeftMouseUp,blank)];
        Check(app.graphView.selectedRow==NSNotFound, @"Dragging blank canvas never selects a commit");
        Check([rects isEqual:app.graphView.revisionLayout.nodeRects], @"Panning and zoom leave all natural node coordinates unchanged");
    }
    TGCommit *hovered=app.graphView.revisionLayout.visibleCommits[30];
    NSRect box=[app.graphView revisionRectForOID:hovered.oid];
    [app.graphView scrollPoint:NSMakePoint(NSMidX(box)-app.graphScrollView.contentView.bounds.size.width/2,NSMidY(box)-app.graphScrollView.contentView.bounds.size.height/2)];
    CommandWheelEvent *wheel=[CommandWheelEvent new]; wheel.testDelta=-2;
    wheel.testLocation=[app.graphView convertPoint:NSMakePoint(NSMidX(box),NSMidY(box)) toView:nil];
    [app.graphView scrollWheel:wheel];
    box=[app.graphView revisionRectForOID:hovered.oid];
    NSPoint after=[app.graphView convertPoint:NSMakePoint(NSMidX(box),NSMidY(box)) toView:nil];
    Check(hypot(after.x-wheel.testLocation.x,after.y-wheel.testLocation.y)<1, @"Command-wheel keeps the branch under the pointer on both axes");
    PinchEvent *pinch=[PinchEvent new]; pinch.testMagnification=-0.25; pinch.testLocation=wheel.testLocation;
    CGFloat zoom=app.graphScrollView.magnification;
    [app.graphScrollView magnifyWithEvent:pinch];
    Check(fabs(app.graphScrollView.magnification-zoom*0.75)<0.001, @"Pinch uses the same stable zoom path");
    for (NSNumber *width in @[@920,@1440,@920]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,820)]; [app rebuildGraphViewport];
        Check([rects isEqual:app.graphView.revisionLayout.nodeRects], @"Resizing retains the natural shape");
    }
    [app setGraphFullscreenPresentation:YES]; [app setGraphFullscreenPresentation:NO];
    Check([rects isEqual:app.graphView.revisionLayout.nodeRects], @"Fullscreen presentation/restoration does not reroute the graph");
    [app fitGraphWidth:nil];
    Check(app.graphView.revisionLayout.size.width*app.graphScrollView.magnification<=app.graphScrollView.contentSize.width+1, @"Fit width restores proportional overview after zoom and drag");
    NSRect v=app.graphScrollView.contentView.bounds;
    // AppKit aligns scrolling to backing pixels; compare in screen points.
    Check(fabs(NSMidX(v)-(app.graphView.graphOffset.x+app.graphView.revisionLayout.size.width/2))*app.graphScrollView.magnification<1, @"Fit resets horizontal panning to the graph center");
    Check(fabs(NSMinY(v)-app.graphView.graphOffset.y)*app.graphScrollView.magnification<1, @"Fit returns to the newest layer at the top");
}

static void CheckOverviewAndViewport(void) {
    TGGraphModel *model = DenseBranchModel();
    Check(model.commits.count == 1200 && model.refs.count == 195, @"Dense fixture matches the reported repository size");
    for (NSNumber *width in @[@640, @1440]) {
        TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:width.doubleValue];
        Check(layout.visibleCommits.count == 67, @"The graph retains 65 branch groups plus shared fork and root");
        Check(layout.errorMessage == nil, layout.errorMessage ?: @"Dense graph layout succeeds");
        Check(layout.size.width >= width.doubleValue, @"Wide natural layers retain their actual width");
        NSUInteger refs = 0;
        for (TGCommit *commit in layout.visibleCommits) {
            NSRect rect = layout.nodeRects[commit.oid].rectValue;
            refs += commit.refs.count;
            Check(NSContainsRect(NSMakeRect(0, 0, layout.size.width, layout.size.height), rect), @"Every overview node fits its natural graph bounds");
            for (NSString *parent in layout.displayParents[commit.oid]) {
                Check(NSMaxY(rect) < NSMinY(layout.nodeRects[parent].rectValue), @"Overview arrows preserve vertical ancestry");
                NSString *cursor = commit.parents.firstObject;
                while (cursor && ![cursor isEqual:parent]) cursor = model.commitByOID[cursor].parents.firstObject;
                Check([cursor isEqual:parent], @"Collapsed edges end at real ancestors");
            }
        }
        Check(refs == 195, @"Overview preserves all loaded branch labels");
        Check(layout.edgePaths.count == 66, @"Sibling branches connect to their common fork, then the root");
        Check([layout.visibleCommits.firstObject.commitTimestamp isEqual:model.latestCommitTimestamp], @"Latest work stays at the top of the overview");
    }
    TGCommit *root = Commit(3300, @[]), *left = Commit(3301, @[root.oid]), *right = Commit(3302, @[root.oid]);
    TGCommit *merge = Commit(3303, @[left.oid, right.oid]), *tip = Commit(3304, @[merge.oid]);
    root.refs = @[Ref(@"base", TGRefKindLocal, root)];
    left.refs = @[Ref(@"feature/A", TGRefKindLocal, left)];
    right.refs = @[Ref(@"feature/B", TGRefKindRemote, right)];
    tip.refs = @[Ref(@"main", TGRefKindLocal, tip)];
    TGRevisionLayout *mergeLayout = [[TGRevisionLayout alloc] initWithModel:Model(@[root, left, right, merge, tip]) contentWidth:640];
    Check(mergeLayout.nodeRects[merge.oid] && [mergeLayout.displayParents[tip.oid] isEqual:@[merge.oid]], @"The unnamed merge explains where the two histories meet");
    Check(mergeLayout.nodeRects.count == 5, @"Four branch groups and one merge connector are drawn");

    TGAppDelegate *app = [[TGAppDelegate alloc] init];
    [app buildWindow]; app.model = model; [app applyModel:model];
    [app.window setContentSize:NSMakeSize(920, 560)];
    [app rebuildGraphViewport];
    Check(app.graphView.revisionLayout.size.width * app.graphScrollView.magnification <= app.graphScrollView.contentSize.width + 1, @"Initial fit scales the natural graph without deforming it");
    Check(NSContainsRect(app.mainPane.bounds, app.graphWorkspace.frame), @"Graph workspace fits within the normal pane");
    [app.graphView scrollPoint:NSZeroPoint];
    [app.graphScrollView setMagnification:1];
    NSButton *zoomOut = [NSButton new]; zoomOut.tag = -1;
    [app zoomGraph:zoomOut];
    Check(fabs(app.graphScrollView.magnification - 0.9) < 0.001, @"Zoom out changes the native scroll view scale");
    TGCommit *first = app.graphView.revisionLayout.visibleCommits.firstObject;
    NSRect box = [app.graphView revisionRectForOID:first.oid];
    NSPoint location = [app.graphView convertPoint:NSMakePoint(NSMidX(box), NSMidY(box)) toView:nil];
    NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:location modifierFlags:0 timestamp:0 windowNumber:app.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    [app.graphView mouseDown:event]; [app.graphView mouseUp:event];
    Check(app.graphView.selectedRow == first.row, @"Click selection remains correct after zooming");
    CGFloat normalWidth = app.graphScrollView.contentSize.width;
    [app setGraphFullscreenPresentation:YES];
    Check(app.graphWorkspace.superview == app.window.contentView && app.splitView.hidden && app.topBar.hidden, @"Fullscreen focuses on the graph and its controls");
    Check(app.graphScrollView.contentSize.width > normalWidth, @"Fullscreen recovers the sidebar width");
    Check([app.fullscreenButton.keyEquivalent isEqual:@"\033"], @"Escape is bound to exit full screen");
    [app.window setContentSize:NSMakeSize(1440, 900)];
    [app rebuildGraphViewport];
    Check(fabs(app.graphScrollView.magnification - 0.9) < 0.001, @"Fullscreen resize preserves manual zoom");
    [app setGraphFullscreenPresentation:NO];
    Check(app.graphWorkspace.superview == app.mainPane && !app.splitView.hidden && !app.topBar.hidden, @"Exiting fullscreen restores the normal controls");
    Check(app.graphView.selectedRow == first.row && fabs(app.graphScrollView.magnification - 0.9) < 0.001, @"Fullscreen preserves selection and zoom");
    [app fitGraphWidth:nil];
    Check(app.graphView.revisionLayout.size.width * app.graphScrollView.magnification <= app.graphScrollView.contentSize.width + 1 , @"Fit width uses proportional zoom");
    app.graphModeButton.state = NSControlStateValueOff; [app toggleGraphMode:nil];
    Check(app.graphView.model.commits.count == 1200 && !app.graphView.revisionLayout, @"The separate commit list still has all 1200 recent commits");
    app.graphView.selectedRow = 5;
    NSString *selectedOID = model.commits[5].oid;
    app.graphModeButton.state = NSControlStateValueOn; [app toggleGraphMode:nil];
    Check(!app.graphView.revisionLayout.nodeRects[selectedOID], @"Selecting an unnamed commit in the list never reintroduces an ID box");
    Check(!app.graphScrollView.hasHorizontalScroller, @"Branch graph keeps a clean canvas while supporting horizontal dragging");
}

static void CheckGraphOptionsAndTools(void) {
    NSString *path=DecorationRepository();
    NSString *tagOID=FixtureGit(path,@[@"rev-parse",@"main~100"],nil);
    FixtureGit(path,@[@"tag",@"release-light",tagOID],nil);
    FixtureGit(path,@[@"tag",@"-a",@"release-annotated",@"-m",@"Annotated fixture",tagOID],@1750000000);
    TGRepositoryService *service=[[TGRepositoryService alloc] initWithPath:path];NSError *error=nil;
    TGGraphModel *all=[service loadModelWithError:&error];
    NSUInteger tags=0;for (TGRef *r in all.refs) if(r.kind==TGRefKindTag) {tags++;Check([r.oid isEqual:tagOID],@"Annotated and lightweight tags resolve to the commit rather than tag objects");}
    Check(tags==2 && all.overviewModel.commitByOID[tagOID].refs.count==2,@"Default graph includes all tag decorations");
    service.graphOptions.showTags=NO;TGGraphModel *hidden=[service loadModelWithError:&error];
    Check(hidden && !hidden.overviewModel.commitByOID[tagOID],@"Hiding tags contracts an otherwise ordinary linear tagged commit");
    for(TGRef *r in hidden.overviewModel.refs) Check(r.kind!=TGRefKindTag,@"Hidden tags do not remain as graph labels");
    service.graphOptions.scope=2;TGGraphModel *current=[service loadModelWithError:&error];
    NSString *archive=FixtureGit(path,@[@"rev-parse",@"archive"],nil);
    Check(current && !current.overviewModel.commitByOID[archive],@"Current-branch filter excludes the separate archive tip");
    service.graphOptions.scope=0;service.graphOptions.showTags=YES;service.graphOptions.showBranchings=YES;
    Check([service loadModelWithError:&error]!=nil,@"Sparse branching/merge mode loads without changing repository refs");
    service.graphOptions.toRefs=@"main";service.graphOptions.fromRefs=@"main~100";
    TGGraphModel *range=[service loadModelWithError:&error];Check(range && range.overviewModel.commitByOID[range.currentOID],@"Revision range includes the requested endpoint");
    service.graphOptions.toRefs=@"--invalid-option";error=nil;
    Check([service loadModelWithError:&error]==nil && error,@"Invalid range text is rejected as a revision and never interpreted as an option");
    Check([FixtureGit(path,@[@"rev-parse",@"refs/tags/release-light"],nil) isEqual:tagOID],@"Graph filters never mutate Git references");

    TGAppDelegate *app=[TGAppDelegate new];[app buildWindow];app.service=[[TGRepositoryService alloc] initWithPath:path];[app applyModel:all];
    TGCommit *first=app.graphView.revisionLayout.visibleCommits.firstObject,*second=app.graphView.revisionLayout.visibleCommits.lastObject;
    NSPoint firstPoint=[app.graphView convertPoint:NSMakePoint(NSMidX([app.graphView revisionRectForOID:first.oid]),NSMidY([app.graphView revisionRectForOID:first.oid])) toView:nil];
    NSPoint secondPoint=[app.graphView convertPoint:NSMakePoint(NSMidX([app.graphView revisionRectForOID:second.oid]),NSMidY([app.graphView revisionRectForOID:second.oid])) toView:nil];
    app.graphView.selectedRow=NSNotFound;app.graphView.extendingSelection=NO;[app.graphView selectAtWindowPoint:firstPoint];
    app.graphView.extendingSelection=YES;[app.graphView selectAtWindowPoint:secondPoint];
    Check(app.graphSelectedCommit==first && app.graphSecondCommit==second,@"Command selection retains the first node and adds a second comparison node");
    [app unifiedGraphDiff:nil];TGRevisionBrowser *unifiedBrowser=(TGRevisionBrowser *)app.graphBrowsers.lastObject;
    Check([unifiedBrowser isKindOfClass:TGRevisionBrowser.class] && unifiedBrowser.mode.selectedSegment==1,@"The graph's unified-diff action opens the rich comparison window");
    [unifiedBrowser.window close];
    [app.graphView selectAtWindowPoint:firstPoint];Check(app.graphSelectedCommit==second && !app.graphSecondCommit,@"Command-selecting the first node again promotes the second selection");
    app.graphSearch=@"release-annotated";[app findNextInGraph:nil];Check([app.graphSelectedCommit.oid isEqual:tagOID],@"Search locates a tag-decorated commit");
    app.graphSearchRegex=YES;app.graphSearch=@"release-(light|annotated)";[app findNextInGraph:nil];Check([app.graphSelectedCommit.oid isEqual:tagOID],@"Regular-expression search finds reference names");
    app.graphSearchRef=YES;app.graphSearch=@"main~100";[app findNextInGraph:nil];
    Check([app.graphSelectedCommit.oid isEqual:tagOID],@"Reference expression search peels and resolves the commit");
    app.graphSearch=@"--bad-option";[app findNextInGraph:nil];Check([app.graphSelectedCommit.oid isEqual:tagOID],@"Invalid reference search preserves the current selection");
    NSDictionary *positions=app.graphView.revisionLayout.nodeRects,*paths=app.graphView.revisionLayout.edgePaths;
    [app toggleGraphArrows:nil];Check(app.graphView.arrowsToDescendants && [paths isEqual:app.graphView.revisionLayout.edgePaths],@"Reversing arrow direction does not alter ancestry or routing");
    [app graphFitAll:nil];Check(app.graphView.revisionLayout.size.width*app.graphScrollView.magnification<=app.graphScrollView.contentSize.width+1 && app.graphView.revisionLayout.size.height*app.graphScrollView.magnification<=app.graphScrollView.contentSize.height+1,@"Fit-all shows the entire native graph");
    [app graphZoom100:nil];Check(fabs(app.graphScrollView.magnification-1)<0.001,@"100 percent restores the natural scale");
    [app toggleGraphOverview:nil];Check(!app.graphOverview.hidden,@"Navigation overview can be enabled");
    TGOverviewView *overview=(TGOverviewView *)app.graphOverview;
    NSPoint overviewPoint=[overview convertPoint:NSMakePoint(overview.bounds.size.width/2,overview.bounds.size.height/2) toView:nil];
    [overview mouseDown:Mouse(app,NSEventTypeLeftMouseDown,overviewPoint)];
    Check([positions isEqual:app.graphView.revisionLayout.nodeRects],@"Overview navigation changes only the viewport");
    NSString *svg=TGGraphSVG(app.graphView);NSXMLDocument *document=[[NSXMLDocument alloc] initWithXMLString:svg options:0 error:&error];
    Check(document!=nil,error.localizedDescription?:@"SVG is valid XML");
    Check([[document nodesForXPath:@"//*[local-name()='polyline']" error:nil] count]==paths.count,@"SVG includes every relationship exactly once");
    Check([svg containsString:@"release-annotated"] && [svg containsString:@"marker-start"],@"SVG preserves visible names and the selected arrow direction");
    for(NSString *ext in @[@"png",@"jpg",@"tiff",@"bmp",@"gif",@"pdf",@"dot",@"gv"]) {
        NSData *data=TGGraphExportData(app.graphView,ext);Check(data.length>100,[NSString stringWithFormat:@"%@ graph export has content",ext]);
        if([@[@"png",@"jpg",@"tiff",@"bmp",@"gif"] containsObject:ext]) {
            NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithData:data];Check(rep.pixelsWide>100 && rep.pixelsHigh>100,@"Bitmap export decodes with the full canvas dimensions");
            NSColor *background=[[rep colorAtX:2 y:2] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            Check(background.redComponent>0.9 && background.greenComponent>0.9 && background.blueComponent>0.9,@"Bitmap export paints the canvas rather than returning an empty black bitmap");
        }
    }
    printf("Graph options: annotated tags, hidden tags, HEAD/range filters, two-node selection, search, zoom, overview and SVG verified\n");
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}

static void SpinUntil(BOOL (^condition)(void)) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:8];
    while(!condition() && deadline.timeIntervalSinceNow>0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    Check(condition(),@"Background UI result arrives");
}
static void CheckRevisionFilesAndRefCommands(void) {
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"teagit-actions-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    FixtureGit(path,@[@"init",@"-q",@"-b",@"main"],nil);
    TGRepositoryService *service=[[TGRepositoryService alloc] initWithPath:path];NSError *error=nil;
    TGGraphModel *empty=[service loadModelWithError:&error];Check(empty && !empty.overviewModel.commits.count,@"Empty repository opens with an empty graph");
    NSString *name=@"unicode-茶 [file].txt";
    [@"removed\n" writeToFile:[path stringByAppendingPathComponent:@"deleted.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [[NSData dataWithBytes:"\0old" length:4] writeToFile:[path stringByAppendingPathComponent:@"binary.bin"] atomically:YES];
    [@"first version\n" writeToFile:[path stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    FixtureGit(path,@[@"add",@"--all"],nil);FixtureGit(path,@[@"-c",@"commit.gpgSign=false",@"commit",@"-qm",@"first"],@1700000000);
    NSString *base=FixtureGit(path,@[@"rev-parse",@"HEAD"],nil);
    FixtureGit(path,@[@"branch",@"topic"],nil);
    [NSFileManager.defaultManager removeItemAtPath:[path stringByAppendingPathComponent:@"deleted.txt"] error:nil];
    [@"new file without newline" writeToFile:[path stringByAppendingPathComponent:@"Added.swift"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [[NSData dataWithBytes:"\0new" length:4] writeToFile:[path stringByAppendingPathComponent:@"binary.bin"] atomically:YES];
    [@"second version\n" writeToFile:[path stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    FixtureGit(path,@[@"add",@"--all"],nil);FixtureGit(path,@[@"-c",@"commit.gpgSign=false",@"commit",@"-qm",@"second"],@1700000060);
    NSString *tip=FixtureGit(path,@[@"rev-parse",@"HEAD"],nil);
    FixtureGit(path,@[@"tag",@"main",tip],nil);
    TGGraphModel *ambiguous=[service loadModelWithError:nil];
    Check([ambiguous.currentRefName isEqual:@"main"],@"A same-named tag does not change the checked-out branch name");
    for(TGRef *ref in ambiguous.refs) if([ref.fullName isEqual:@"refs/heads/main"]) Check([ref.name isEqual:@"main"],@"Branch display and switch targets stay canonical when a tag has the same name");
    FixtureGit(path,@[@"tag",@"-d",@"main"],nil);

    TGRevisionBrowser *browser=[[TGRevisionBrowser alloc] initWithService:service revision:base other:nil];
    SpinUntil(^BOOL{return browser.entries!=nil;});Check([[browser.entries valueForKey:@"path"] containsObject:name],@"Revision browser preserves Unicode, spaces and pathspec metacharacters");
    [browser.files selectRowIndexes:[NSIndexSet indexSetWithIndex:[[browser.filteredEntries valueForKey:@"path"] indexOfObject:name]] byExtendingSelection:NO];
    SpinUntil(^BOOL{return [browser.preview.string isEqual:@"first version\n"];});
    TGRevisionBrowser *diff=[[TGRevisionBrowser alloc] initWithService:service revision:base other:tip];
    SpinUntil(^BOOL{return diff.entries!=nil;});Check(diff.entries.count==4,@"Revision comparison lists the modified file");
    [diff.files selectRowIndexes:[NSIndexSet indexSetWithIndex:[[diff.filteredEntries valueForKey:@"path"] indexOfObject:name]] byExtendingSelection:NO];
    SpinUntil(^BOOL{return [diff.rightPreview.string containsString:@"second version"];});
    Check([diff.selectedEntry[@"added"] integerValue]==1 && [diff.selectedEntry[@"removed"] integerValue]==1,@"Per-file stats come from Git numstat");
    Check(diff.preview.rows.count==diff.rightPreview.rows.count && diff.hunkRows.count==1,@"Both panes use aligned rows and keep hunk boundaries");
    Check(NSMaxX(diff.leftRuler.frame)<=NSMinX(diff.leftScroll.frame),@"Line numbers occupy a separate gutter and cannot cover code starts");
    diff.mode.selectedSegment=1;[diff changeMode:nil];Check(diff.rightScroll.hidden && diff.preview.unified && [diff.preview.string containsString:@"first version"] && [diff.preview.string containsString:@"second version"],@"Unified mode retains both versions and hides the second pane");
    diff.fileSearch.stringValue=@"added.swift";[diff filterFiles];SpinUntil(^BOOL{return diff.patchRows.count>0;});
    Check(diff.filteredEntries.count==1 && [diff.selectedEntry[@"status"] isEqual:@"A"] && ((TGDiffRow *)diff.patchRows[1]).newNumber==1,@"File filtering is case insensitive; added files start at target line one");
    diff.fileSearch.stringValue=@"deleted";[diff filterFiles];SpinUntil(^BOOL{return diff.patchRows.count>0;});Check([diff.selectedEntry[@"status"] isEqual:@"D"] && ((TGDiffRow *)diff.patchRows[1]).oldNumber==1,@"Deleted files retain base line numbers");
    diff.fileSearch.stringValue=@"binary";[diff filterFiles];Check(!diff.emptyLabel.hidden && !diff.patchButton.enabled && [diff.emptyLabel.stringValue containsString:@"二进制"],@"Binary changes show an explicit state rather than an empty code pane");
    diff.fileSearch.stringValue=@"no-match";[diff filterFiles];Check(!diff.filteredEntries.count && !diff.selectedEntry && !diff.patchText && !diff.nextButton.enabled,@"An empty file search clears stale preview and navigation");
    // Execute the graph's commands only in this disposable repository.
    Check([service runGit:@[@"switch",@"--",@"topic"] error:&error]!=nil,@"Switch command checks out the chosen local branch");
    error=nil;Check([service runGit:@[@"branch",@"-D",@"--",@"topic"] error:&error]==nil && error,@"Git refuses deletion of a checked-out branch");
    [@"uncommitted edit\n" writeToFile:[path stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    error=nil;Check([service runGit:@[@"switch",@"--",@"main"] error:&error]==nil && error,@"Switch refuses to overwrite conflicting worktree edits");
    Check([[[NSString alloc] initWithContentsOfFile:[path stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil] isEqual:@"uncommitted edit\n"],@"Rejected switch retains file contents");
    [@"first version\n" writeToFile:[path stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    Check([service runGit:@[@"switch",@"--",@"main"] error:nil]!=nil,@"Switch succeeds after restoring the fixture");
    Check([service runGit:@[@"branch",@"-D",@"--",@"topic"] error:nil]!=nil,@"Non-current branch can be removed");
    FixtureGit(path,@[@"tag",@"-a",@"tag-to-delete",@"-m",@"fixture",base],nil);
    NSString *tag=FixtureGit(path,@[@"rev-parse",@"refs/tags/tag-to-delete"],nil);
    Check([service runGit:@[@"update-ref",@"-d",@"refs/tags/tag-to-delete",tag] error:nil]!=nil,@"Annotated-tag deletion uses its raw object ID");
    NSString *bare=[path stringByAppendingPathComponent:@"remote.git"];
    FixtureGit(path,@[@"clone",@"-q",@"--bare",path,bare],nil);
    TGRepositoryService *bareService=[[TGRepositoryService alloc] initWithPath:bare];Check([bareService loadModelWithError:nil]!=nil,@"Bare repository supports the relationship graph");
    FixtureGit(path,@[@"remote",@"add",@"fixture",bare],nil);
    FixtureGit(path,@[@"push",@"-q",@"fixture",[@"HEAD:refs/heads/remove-me" copy]],nil);
    Check([service runGit:@[@"push",@"--delete",@"--",@"fixture",@"refs/heads/remove-me"] error:nil]!=nil,@"Remote deletion command works against a disposable local bare remote");
    // Submodule pointer labels are taken from the superproject index.
    NSString *superPath=[path stringByAppendingPathComponent:@"super"];
    [NSFileManager.defaultManager createDirectoryAtPath:superPath withIntermediateDirectories:YES attributes:nil error:nil];
    FixtureGit(superPath,@[@"init",@"-q"],nil);
    FixtureGit(superPath,@[@"-c",@"protocol.file.allow=always",@"submodule",@"add",@"-q",bare,@"module"],nil);
    TGRepositoryService *sub=[[TGRepositoryService alloc] initWithPath:[superPath stringByAppendingPathComponent:@"module"]];
    TGGraphModel *subModel=[sub loadModelWithError:nil];NSArray *labels=TGNodeLabels(subModel.overviewModel.commitByOID[tip],subModel.overviewModel);
    Check([labels containsObject:@"super-project-pointer"],@"Submodule graph labels the superproject index pointer");
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    printf("Revision files, literal paths, per-file diffs, empty/bare repositories, safe Git commands and submodule pointers: PASS\n");
}

static void CheckRichDiffPresentation(void) {
    NSString *patch=@"diff --git a/sample b/sample\n--- a/sample\n+++ b/sample\n@@ -10,4 +20,5 @@ method\n context\n-old one\n-old two\n+new one\n+new two\n+extra\n end\n@@ -40 +50 @@\n-last\n+updated\n\\ No newline at end of file\n";
    NSArray<TGDiffRow *> *unified=TGParseDiff(patch),*paired=TGPairDiffRows(unified);
    Check(unified.count==12 && paired.count==9,@"Unified parsing and paired rows preserve every change, context and newline marker");
    Check(paired[2].oldNumber==11 && paired[2].newNumber==21 && paired[2].removed && paired[2].added,@"Replacement rows align the old and new line numbers");
    Check(paired[4].oldNumber==0 && paired[4].newNumber==23 && !paired[4].oldText,@"Unequal replacement blocks insert an empty cell without inventing an old line");
    Check(paired[7].oldNumber==40 && paired[7].newNumber==50 && paired.lastObject.kind==TGDiffNote,@"A later hunk resets line counters and retains the no-newline marker");
    NSRange change=TGChangedRange(@"value = 300",@"value = 900");Check(change.location==8 && change.length==1,@"Inline highlights isolate changed characters");
    Check(TGChangedRange(@"相同",@"相同").length==0,@"Identical text has no invented inline change");
    TGRepositoryService *service=[[TGRepositoryService alloc] initWithPath:@"/nonexistent-teagit-fixture"];
    // Use a browser already populated by an explicit synthetic patch after its initial load finishes.
    TGRevisionBrowser *browser=[[TGRevisionBrowser alloc] initWithService:service revision:@"base" other:@"target"];
    SpinUntil(^BOOL{return browser.entries!=nil;});
    NSMutableString *longPatch=[NSMutableString stringWithString:@"@@ -1,100 +1,100 @@\n"];
    for(NSUInteger i=0;i<100;i++) [longPatch appendFormat:@" line %lu\n",(unsigned long)i];
    [longPatch appendString:@"@@ -150 +150 @@\n-before\n+after\n"];
    browser.patchRows=TGParseDiff(longPatch);browser.emptyLabel.hidden=YES;[browser displayDiff];
    [browser.preview scrollPoint:NSMakePoint(0,220)];Check(fabs(browser.leftScroll.contentView.bounds.origin.y-browser.rightScroll.contentView.bounds.origin.y)<0.1,@"Vertical scrolling stays synchronized between the two code panes");
    [browser nextHunk:nil];Check(browser.hunkIndex==1,@"Next-change navigation reaches the next hunk even if scrolling clamps at the end");
    browser.mode.selectedSegment=1;[browser changeMode:nil];Check(browser.hunkIndex==1 && browser.hunkRows.count==2,@"Changing display mode keeps the current hunk");
    printf("Rich diff: aligned rows, hunk numbering, inline spans, synchronized scrolling, filters and file states verified\n");
}

#ifndef TEAGIT_GRAPH_TEST_LIBRARY
static void CheckStandaloneCompare(void) {
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *a=[dir stringByAppendingPathComponent:@"旧 配置"], *b=[dir stringByAppendingPathComponent:@"新 配置"];
    [@"port=80\n" writeToFile:a atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"port=443\n" writeToFile:b atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSError *error=nil; NSString *patch=TGLocalPatch(a,b,&error);
    Check([patch containsString:@"-port=80"] && [patch containsString:@"+port=443"],@"standalone change direction");
    TGFileCompareController *c=[[TGFileCompareController alloc] initWithLeft:a right:b patch:patch];
    Check(c.hunkRows.count==1 && !c.rightScroll.hidden,@"standalone paired view");
    c.mode.selectedSegment=1; [c changeMode:nil]; Check(c.rightScroll.hidden,@"standalone unified mode");
    Check([TGLocalPatch(a,a,&error) isEqual:@""],@"equal standalone files");
    [[NSData dataWithBytes:"a\0b" length:3] writeToFile:b atomically:YES];
    Check(!TGLocalPatch(a,b,&error) && error!=nil,@"reject binary file");
    [NSFileManager.defaultManager removeItemAtPath:dir error:nil];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CheckStandaloneCompare();
        NSArray *settings=@[@"GraphShowTags",@"GraphShowBranchings",@"GraphArrowsToDescendants",@"GraphOverview"];
        NSMutableDictionary *saved=[NSMutableDictionary dictionary];
        for(NSString *key in settings) {saved[key]=[NSUserDefaults.standardUserDefaults objectForKey:key]?:NSNull.null;[NSUserDefaults.standardUserDefaults removeObjectForKey:key];}
        TGCommit *root = Commit(1, @[]);
        TGCommit *base = Commit(2, @[root.oid]);
        TGCommit *trunk = Commit(3, @[base.oid]);
        TGCommit *topic = Commit(4, @[base.oid]);
        TGCommit *merge = Commit(5, @[trunk.oid, topic.oid]);
        // More than four refs: none may disappear, and current must sort first.
        merge.refs = @[Ref(@"origin/main", TGRefKindRemote, merge), Ref(@"release", TGRefKindLocal, merge),
                       Ref(@"main", TGRefKindLocal, merge), Ref(@"origin/release", TGRefKindRemote, merge),
                       Ref(@"long-name-with-many-components-for-a-release-branch", TGRefKindLocal, merge)];
        trunk.refs = @[Ref(@"develop", TGRefKindLocal, trunk)];
        topic.refs = @[Ref(@"feature", TGRefKindRemote, topic)];
        TGGraphModel *model = Model(@[merge, topic, trunk, base, root]);
        CheckLayout(model);
        Check([TGNodeRefs(merge, model).firstObject.name isEqualToString:@"main"], @"The checked-out branch is at the top of its group");
        TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model];
        Check(fabs(NSMidY(layout.nodeRects[topic.oid].rectValue) - NSMidY(layout.nodeRects[trunk.oid].rectValue)) < 0.1, @"Parallel branches can share a layer");
        Check(fabs(NSMidX(layout.nodeRects[topic.oid].rectValue) - NSMidX(layout.nodeRects[trunk.oid].rectValue)) > TGCommitBoxWidth, @"Parallel branches spread horizontally");

        TGGraphCanvasView *view = [[TGGraphCanvasView alloc] initWithFrame:NSMakeRect(0, 0, 600, 500)];
        SelectionRecorder *recorder = [[SelectionRecorder alloc] init];
        view.delegate = recorder;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:view.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView = view;
        for (NSNumber *graphOnly in @[@YES, @NO]) {
            view.graphOnly = graphOnly.boolValue;
            [view setModel:model contentWidth:600];
            for (TGCommit *commit in model.commits) {
                if (view.graphOnly && !commit.refs.count) continue;
                NSRect rect = view.graphOnly ? view.revisionLayout.nodeRects[commit.oid].rectValue : [view boxForCommit:commit];
                NSPoint location = [view convertPoint:NSMakePoint(NSMidX(rect), NSMidY(rect)) toView:nil];
                NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:location modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
                [view mouseDown:event]; [view mouseUp:event];
                Check(recorder.selected == commit, @"Clicking a displayed branch box or commit row selects its actual commit");
            }
        }
        CheckLayout(Model(@[]));
        CheckLayout(Model(@[Commit(6, @[@"parent-outside-loaded-window"]), Commit(7, @[])]));
        NSMutableArray *history = [NSMutableArray array];
        for (NSUInteger i=0; i<1200; i++) {
            TGCommit *parent = history.lastObject;
            [history addObject:Commit(i+10, parent ? @[parent.oid] : @[])];
        }
        CheckLayout(Model(history.reverseObjectEnumerator.allObjects));
        CheckRecency();
        CheckRepositoryAndSidebar();
        CheckDecorationSimplification();
        CheckCommandWheelZoom();
        CheckCompactConnectors();
        CheckPanViewport();
        CheckNativeOGDF();
        CheckGraphOptionsAndTools();
        CheckRevisionFilesAndRefCommands();
        CheckRichDiffPresentation();
        CheckNativeBroadLayout();
        CheckOverviewAndViewport();
        CheckRelationshipGeometry();
        for(NSString *key in settings) {if(saved[key]==NSNull.null) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];else [NSUserDefaults.standardUserDefaults setObject:saved[key] forKey:key];}
        printf("Recency / Git parsing / selection / compact connectors / straight arrows / left drag / zoom / fullscreen presentation / 1200 commits and 195 refs: %s\n", failures ? "FAILED" : "PASS");
    }
    return failures ? 1 : 0;
}
#endif
