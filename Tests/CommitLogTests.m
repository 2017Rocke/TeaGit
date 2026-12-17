// Exercise actual Git log output and AppKit selection with disposable data.
#define TEAGIT_TESTING 1
#define main TeaGitApplicationMain
#import "../Sources/main.m"
#undef main

static void RequireLog(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr,"FAIL: %s\n",message.UTF8String); exit(1); }
}
static NSString *LogGit(NSString *path, NSArray *arguments, NSUInteger index) {
    NSTask *task = [NSTask new]; task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/git"];
    task.currentDirectoryURL = [NSURL fileURLWithPath:path]; task.arguments = arguments;
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    [environment addEntriesFromDictionary:@{@"GIT_CONFIG_NOSYSTEM":@"1",@"GIT_CONFIG_GLOBAL":@"/dev/null",
        @"GIT_AUTHOR_NAME":@"Lin Chen",@"GIT_AUTHOR_EMAIL":@"lin@example.invalid",@"GIT_COMMITTER_NAME":@"TeaGit Maintainer",@"GIT_COMMITTER_EMAIL":@"maintainer@example.invalid",
        @"GIT_AUTHOR_DATE":@"2026-09-25T09:30:00+0800",@"GIT_COMMITTER_DATE":[NSString stringWithFormat:@"@%lu +0800",(unsigned long)(1790649000+index*600)]}];
    task.environment = environment; task.standardInput = [NSFileHandle fileHandleForReadingAtPath:@"/dev/null"];
    NSPipe *pipe = NSPipe.pipe; task.standardOutput = pipe;
    NSError *error = nil; RequireLog([task launchAndReturnError:&error],error.localizedDescription);
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile]; [task waitUntilExit]; RequireLog(task.terminationStatus==0,@"Fixture Git command succeeds");
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static void AwaitLog(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!condition() && deadline.timeIntervalSinceNow>0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    RequireLog(condition(),@"Async log request completes");
}
@interface TGRetryLogService : TGRepositoryService
@property(nonatomic) BOOL failNext;
@end
@implementation TGRetryLogService
- (NSString *)runGit:(NSArray<NSString *> *)arguments error:(NSError **)error {
    if (self.failNext) { self.failNext=NO; if(error) *error=[NSError errorWithDomain:@"Fixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Synthetic read failure"}]; return nil; }
    return [super runGit:arguments error:error];
}
@end

static void CaptureLog(TGCommitLogBrowser *browser, NSString *directory, NSString *name, NSSize size, NSAppearanceName appearance) {
    [browser.window setContentSize:size]; browser.window.appearance=[NSAppearance appearanceNamed:appearance];
    [browser displaySelection]; [browser.window makeKeyAndOrderFront:nil]; [browser.window display];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    NSView *view=browser.window.contentView;
    NSBitmapImageRep *bitmap=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    RequireLog([[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[directory stringByAppendingPathComponent:name] atomically:YES],@"Screenshot saved");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication]; NSApp.activationPolicy=NSApplicationActivationPolicyAccessory;
        NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"TeaGit-history-demo-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
        LogGit(path,@[@"init",@"-q"],0); NSString *tree=LogGit(path,@[@"mktree"],0);
        NSString *root=LogGit(path,@[@"commit-tree",tree,@"-m",@"最初的提交 / oldest-only"],0),*tip=root;
        NSArray *subjects=@[@"feat: 提交日志支持按作者和说明搜索",@"fix: 恢复窗口时保留选择和滚动位置",@"docs: 补充 macOS 开发环境配置说明",@"refactor: 整理关系图布局与引用读取",@"test: 覆盖中文路径和多行提交说明"];
        for(NSUInteger i=1;i<=204;i++) tip=LogGit(path,@[@"commit-tree",tree,@"-p",tip,@"-m",subjects[i%subjects.count]],i);
        NSString *branch=LogGit(path,@[@"commit-tree",tree,@"-p",root,@"-m",@"feat: 支持深色模式"],205);
        NSString *message=@"feat(log): 更清晰地阅读每一次提交\n\n将提交列表与完整说明分开展示，快速找到关心的变更。\n\n• 支持搜索作者、提交说明和提交 ID\n• 保留作者与提交者的独立时间\n• 历史较多时，可继续加载更早的提交\n\n边界说明：保留中文、emoji 🍵、制表符\t以及控制分隔符 \x1e / \x1f。\n";
        tip=LogGit(path,@[@"commit-tree",tree,@"-p",tip,@"-p",branch,@"-m",message],206);
        LogGit(path,@[@"update-ref",@"refs/heads/main",tip],206); LogGit(path,@[@"symbolic-ref",@"HEAD",@"refs/heads/main"],206);
        LogGit(path,@[@"tag",@"v0.2.4-preview",tip],206);
        TGRepositoryService *service=[[TGRepositoryService alloc] initWithPath:path];
        TGCommitLogBrowser *browser=[[TGCommitLogBrowser alloc] initWithService:service revision:tip label:@"main"];
        AwaitLog(^BOOL{return !browser.loading;});
        RequireLog(!browser.loadError && browser.entries.count==200 && browser.hasMore,@"First page has 200 commits with more available");
        NSDictionary *first=browser.entries.firstObject;
        RequireLog([first[@"oid"] isEqual:tip] && [first[@"message"] isEqual:message],@"Actual Git output preserves Unicode, newlines and control separators");
        RequireLog(![first[@"author"] isEqual:first[@"committer"]] && ![first[@"authorDate"] isEqual:first[@"commitDate"]],@"Author and committer are not conflated");
        RequireLog([browser.detailText.string containsString:@"创作时间"] && [browser.detailText.string containsString:@"提交时间"] && [browser.detailKind.stringValue isEqual:@"合并提交"],@"Detail includes distinct dates and merge information");
        RequireLog([browser.selectedEntry[@"oid"] isEqual:tip] && browser.idButton.enabled,@"First commit is selected without a click");
        if(argc==3 && strcmp(argv[1],"--screenshots")==0) {
            NSString *output=[NSString stringWithUTF8String:argv[2]]; [NSFileManager.defaultManager createDirectoryAtPath:output withIntermediateDirectories:YES attributes:nil error:nil];
            browser.context.stringValue=@"TeaGit Demo   /   main   ·   从此提交向前查看历史";
            CaptureLog(browser,output,@"commit-log-light.png",NSMakeSize(1120,740),NSAppearanceNameAqua);
            CaptureLog(browser,output,@"commit-log-dark.png",NSMakeSize(1120,740),NSAppearanceNameDarkAqua);
            CaptureLog(browser,output,@"commit-log-compact.png",NSMakeSize(900,560),NSAppearanceNameAqua);
        }
        browser.search.stringValue=@"OLDEST-ONLY"; [browser filterEntries];
        RequireLog(browser.filteredEntries.count==0 && !browser.idButton.enabled && [browser.footer.stringValue containsString:@"已加载"],@"Empty search states its limited scope and disables copying");
        // A new branch tip cannot shift pages that are anchored to the original OID.
        NSString *later=LogGit(path,@[@"commit-tree",tree,@"-p",tip,@"-m",@"later-not-in-snapshot"],207); LogGit(path,@[@"update-ref",@"refs/heads/main",later],207);
        [browser loadNextPage:nil]; AwaitLog(^BOOL{return !browser.loading;});
        RequireLog(browser.entries.count==207 && !browser.hasMore && browser.filteredEntries.count==1,@"Next page is complete despite branch movement, and reapplies active search");
        RequireLog([browser.selectedEntry[@"oid"] isEqual:root],@"Search finds an older commit after loading more");
        NSSet *oids=[NSSet setWithArray:[browser.entries valueForKey:@"oid"]]; RequireLog(oids.count==207 && ![oids containsObject:later],@"Pages contain no duplicate or new snapshot commits");
        browser.search.stringValue=@"LIN@EXAMPLE.INVALID"; [browser filterEntries]; RequireLog(browser.filteredEntries.count==207,@"Email search is case insensitive");
        browser.search.stringValue=TGLogShortOID(tip); [browser filterEntries]; RequireLog(browser.filteredEntries.count==1 && [browser.selectedEntry[@"oid"] isEqual:tip],@"Search accepts abbreviated IDs");
        browser.search.stringValue=@""; [browser filterEntries]; RequireLog([browser.selectedEntry[@"oid"] isEqual:tip],@"Clearing search keeps selected commit");
        NSError *parseError=nil; RequireLog(TGParseCommitLog(@"incomplete\0record",&parseError)==nil && parseError!=nil,@"Malformed output fails explicitly");
        RequireLog(TGParseCommitLog(@"",nil).count==0,@"Empty history is valid");
        TGRetryLogService *retry=[[TGRetryLogService alloc] initWithPath:path]; retry.failNext=YES;
        TGCommitLogBrowser *failed=[[TGCommitLogBrowser alloc] initWithService:retry revision:tip label:@"retry"];
        AwaitLog(^BOOL{return !failed.loading;}); RequireLog([failed.detailText.string containsString:@"Synthetic read failure"] && failed.loadButton.enabled,@"Failure explains the error and offers retry");
        [failed loadNextPage:nil]; AwaitLog(^BOOL{return !failed.loading;}); RequireLog(failed.entries.count==200 && !failed.loadError,@"Retry recovers");
        retry.failNext=YES; [failed loadNextPage:nil]; AwaitLog(^BOOL{return !failed.loading;}); RequireLog(failed.entries.count==200 && failed.hasMore,@"Failed later page preserves history");
        [failed loadNextPage:nil]; AwaitLog(^BOOL{return !failed.loading;}); RequireLog(failed.entries.count==207,@"Page retry uses original offset");
        TGAppDelegate *app=[TGAppDelegate new]; app.service=service;
        TGCommit *selected=[TGCommit new]; selected.oid=tip; selected.shortOID=TGLogShortOID(tip); selected.refs=@[];
        TGGraphModel *model=[TGGraphModel new]; model.commits=@[selected]; model.refs=@[]; model.commitByOID=@{tip:selected};
        app.graphView=[[TGGraphCanvasView alloc] initWithFrame:NSMakeRect(0,0,400,300)]; app.graphView.model=model; app.graphView.selectedRow=0;
        [app showGraphLog:nil]; TGCommitLogBrowser *opened=(TGCommitLogBrowser *)app.graphBrowsers.lastObject;
        RequireLog([opened isKindOfClass:TGCommitLogBrowser.class],@"Graph action opens the structured log browser");
        AwaitLog(^BOOL{return !opened.loading;});
        RequireLog([opened.revision isEqual:tip],@"Graph action anchors history at the selected commit");
        [opened.window close]; RequireLog(app.graphBrowsers.count==0 && opened.closed,@"Closing removes controller ownership and invalidates pending updates");
        TGCommitLogBrowser *closed=[[TGCommitLogBrowser alloc] initWithService:service revision:tip label:@"close"];
        [closed windowClosing:nil]; AwaitLog(^BOOL{return browser.entries.count==207;});
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
        RequireLog(closed.entries.count==0,@"Closing a window discards pending UI updates");
        [browser.window close]; [failed.window close]; [closed.window close];
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        puts("Commit log: real Git parsing, 207-commit paging, snapshot stability, search, selection, errors/retry and close: PASS");
    }
    return 0;
}
