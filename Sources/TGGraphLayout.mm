#import "TGGraphLayout.h"
#include <ogdf/basic/Graph.h>
#include <ogdf/basic/GraphAttributes.h>
#include <ogdf/layered/SugiyamaLayout.h>
#include <ogdf/layered/OptimalRanking.h>
#include <ogdf/layered/MedianHeuristic.h>
#include <ogdf/layered/FastHierarchyLayout.h>
#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>
#include <unordered_map>
#include <vector>

// Pinned to TortoiseGit's actual OGDF submodule. Keep the algorithms and
// parameters from RevisionGraphWnd.cpp:123-137; do not add a second router.
static NSDictionary *TGComputeOGDF(NSArray<NSDictionary *> *nodes, NSArray<NSDictionary *> *edges) {
    ogdf::Graph graph;
    ogdf::GraphAttributes attrs(graph, ogdf::GraphAttributes::nodeGraphics | ogdf::GraphAttributes::edgeGraphics);
    std::unordered_map<std::string, ogdf::node> byID;
    std::vector<ogdf::node> orderedNodes;
    std::vector<ogdf::edge> orderedEdges;
    for (NSDictionary *input in nodes) {
        std::string key=[input[@"id"] UTF8String];
        double width=[input[@"width"] doubleValue], height=[input[@"height"] doubleValue];
        if (!std::isfinite(width) || !std::isfinite(height) || width <= 0 || height <= 0 || byID.count(key))
            throw std::invalid_argument("Invalid graph node");
        auto node=graph.newNode(); byID.emplace(key,node); orderedNodes.push_back(node);
        attrs.width(node)=width; attrs.height(node)=height;
    }
    for (NSDictionary *input in edges) {
        auto from=byID.find([input[@"from"] UTF8String]), to=byID.find([input[@"to"] UTF8String]);
        if (from==byID.end() || to==byID.end() || from->second==to->second)
            throw std::invalid_argument("Invalid graph relationship");
        orderedEdges.push_back(graph.newEdge(from->second,to->second));
    }
    ogdf::SugiyamaLayout layout;
    layout.setRanking(new ogdf::OptimalRanking);
    layout.setCrossMin(new ogdf::MedianHeuristic);
    auto hierarchy=new ogdf::FastHierarchyLayout;
    hierarchy->layerDistance(30.0);
    hierarchy->nodeDistance(25.0);
    layout.setLayout(hierarchy);
    if (!nodes.count) return @{@"width":@240,@"height":@240,@"nodes":@[],@"edges":@[]};
    layout.call(attrs);

    NSMutableArray *placedNodes=[NSMutableArray array], *placedEdges=[NSMutableArray array];
    double left=std::numeric_limits<double>::infinity(), right=-left, top=left, bottom=right;
    auto include=[&](double x,double y) {
        if (!std::isfinite(x) || !std::isfinite(y)) throw std::runtime_error("Non-finite graph coordinates");
        left=std::min(left,x);right=std::max(right,x);top=std::min(top,y);bottom=std::max(bottom,y);
    };
    for (NSUInteger i=0;i<nodes.count;i++) {
        auto node=orderedNodes[i];
        include(attrs.x(node)-attrs.width(node)/2,attrs.y(node)-attrs.height(node)/2);
        include(attrs.x(node)+attrs.width(node)/2,attrs.y(node)+attrs.height(node)/2);
        [placedNodes addObject:@{@"id":nodes[i][@"id"],@"x":@(attrs.x(node)),@"y":@(attrs.y(node)),
            @"width":@(attrs.width(node)),@"height":@(attrs.height(node))}];
    }
    // TortoiseGit draws source center -> OGDF bends -> destination center,
    // clipping each end against its rectangle plus half the one-point border.
    auto clip=[&](ogdf::node node,ogdf::DPoint toward) {
        double x=attrs.x(node),y=attrs.y(node),dx=toward.m_x-x,dy=toward.m_y-y;
        double tx=std::abs(dx)>1e-12?(attrs.width(node)+1)/2/std::abs(dx):INFINITY;
        double ty=std::abs(dy)>1e-12?(attrs.height(node)+1)/2/std::abs(dy):INFINITY;
        double t=std::min(tx,ty);
        return std::isfinite(t)?ogdf::DPoint(x+t*dx,y+t*dy):toward;
    };
    for (NSUInteger i=0;i<edges.count;i++) {
        auto edge=orderedEdges[i];std::vector<ogdf::DPoint> points;
        points.emplace_back(attrs.x(edge->source()),attrs.y(edge->source()));
        for (auto point:attrs.bends(edge)) points.push_back(point);
        points.emplace_back(attrs.x(edge->target()),attrs.y(edge->target()));
        points.front()=clip(edge->source(),points[1]);
        points.back()=clip(edge->target(),points[points.size()-2]);
        NSMutableArray *path=[NSMutableArray array];
        for (auto point:points) {
            include(point.m_x,point.m_y);
            [path addObject:@{@"x":@(point.m_x),@"y":@(point.m_y)}];
        }
        [placedEdges addObject:@{@"id":edges[i][@"id"],@"points":path}];
    }
    // Only a whole-canvas translation follows OGDF. Relative positions,
    // ranks, bends and central attachment rays remain exactly its output.
    return @{@"width":@(std::max(240.0,right-left+48)),@"height":@(std::max(240.0,bottom-top+80)),
        @"left":@(left),@"right":@(right),@"top":@(top),@"nodes":placedNodes,@"edges":placedEdges};
}

NSDictionary *TGOGDFCoordinates(NSArray<NSDictionary *> *nodes, NSArray<NSDictionary *> *edges,
                               double minimumWidth, NSString **failure) {
    static NSCache<NSArray *,NSDictionary *> *cache;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once,^{ cache=[NSCache new];cache.countLimit=16;lock=[NSObject new]; });
    @synchronized(lock) {
        NSArray *key=@[[nodes copy],[edges copy]];
        NSDictionary *raw=[cache objectForKey:key];
        if (!raw) {
            try { raw=TGComputeOGDF(nodes,edges); }
            catch (const std::exception& error) {
                if (failure) *failure=[@"关系图布局失败：" stringByAppendingString:[NSString stringWithUTF8String:error.what()]];
                return nil;
            } catch (...) {
                if (failure) *failure=@"关系图布局失败，请刷新后重试。";
                return nil;
            }
            [cache setObject:raw forKey:key];
        }
        double width=std::max([raw[@"width"] doubleValue],minimumWidth);
        double shiftX=(width-([raw[@"right"] doubleValue]-[raw[@"left"] doubleValue]))/2-[raw[@"left"] doubleValue];
        double shiftY=40-[raw[@"top"] doubleValue];
        NSMutableArray *resultNodes=[NSMutableArray array], *resultEdges=[NSMutableArray array];
        for (NSDictionary *node in raw[@"nodes"]) {
            NSMutableDictionary *shifted=[node mutableCopy];
            shifted[@"x"]=@([node[@"x"] doubleValue]+shiftX);shifted[@"y"]=@([node[@"y"] doubleValue]+shiftY);
            [resultNodes addObject:shifted];
        }
        for (NSDictionary *edge in raw[@"edges"]) {
            NSMutableArray *points=[NSMutableArray array];
            for (NSDictionary *point in edge[@"points"])
                [points addObject:@{@"x":@([point[@"x"] doubleValue]+shiftX),@"y":@([point[@"y"] doubleValue]+shiftY)}];
            [resultEdges addObject:@{@"id":edge[@"id"],@"points":points}];
        }
        return @{@"width":@(width),@"height":raw[@"height"],@"nodes":resultNodes,@"edges":resultEdges};
    }
}
