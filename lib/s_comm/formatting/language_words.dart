// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The words our own languages come with, for languages.dart. From, in 2026-12:
// github.com/RFuller25/domainlang (editors/vscode/syntaxes),
// github.com/malleum/weavelang (editors/vscode/syntaxes) and
// github.com/sintfoap/crust (internal/builtins/builtins.go).

/// Domain's operations. In this order, "Count By" is found before "Count".
const domainOperations =
    'Zip|Window|While|Values|Unique|Union|Unfold|Transpose|'
    'Topological Sort|Top K Sum|Take While|Take Item|Switch|Sum Each Group|'
    'Sum By|Sum|Subsets|Subgrid|Strongly Connected Components|Split Fields|'
    'Split Each|Split|Sort Nested|Sort By|Sort|Solve Linear System|'
    'Sliding Reduce|Shortest Path|Select Top K|Scan|Rotate Grid|Root|'
    'Reverse|Repeat|Reduce|Read Source|Range|Ragged Columns|Quicksort|'
    'Product By|Product|Polygon Area|Permutations|Partition|Pairs|Pad Grid|'
    'Minimum Spanning Tree|Minimum Cut|Min By|Min|Merge Ranges|Max By|Max|'
    'Match Pattern|Map Weights|Map Values|Map Nodes|Map Keys|Map Elements|'
    'Map Each|Map Cells|Longest Path|Lines|Largest Clique|Join|'
    'Iterate Until Fixed Point|Iterate|Ints|Intersect|Holds|Group By|Fold|'
    'Flood Fill|Flip Grid|Flatten|Find Index|Find Cycle|Find Cells|Find|'
    'Filter Entries|Filter|Fast Forward|Extrapolate|Extract Integers|'
    'Explore|Evolve Counts|Equals|Enumerate|Emit|Drop While|Dijkstra|'
    'Digit Grid|Difference|Count Matching|Count Cells|Count By|Count|'
    'Convert To Sparse Grid|Convert To Set|Convert To Rows|Convert To Map|'
    'Convert To Integers|Convert To Grid|Convert To Graph|'
    'Convert To Floats|Convert To Entries|Convert To Edges|'
    'Convert To Adjacency|Connected Components|Compress Coordinates|'
    'Combine|Combinations|Chunk|Blocks|Binding Vow|BFS|Apply|Any|All Pairs|'
    'All|Accumulate Up';

const domainBuiltins =
    'abs addedge addnode align and around4 around8 at atan2 band bandall '
    'beside blank bnot bor borall box bxor bxorall ceil cellpoints cells '
    'charat chars chebyshev choose chr chunk clamp col cols concat contains '
    'cos countneighbors4 countneighbors8 countof crt degree del deledge '
    'delnode difference digits dirs4 dirs8 divisors divmod draw drop edges '
    'edgesof emptygraph emptylist emptymap emptyset endswith entries '
    'enumerate exp factorial fill first fit flatten flipedges floor '
    'frombase frombin fromdigits fromhex gcd get getor graph has hascycle '
    'hasedge haskey hypot inbounds indegree indexof insert intersect '
    'isalpha isdigit islower isprime isqrt isupper item keys last lcm '
    'leaves length list log log10 log2 lower manhattan mapranges margin max '
    'maxcol maxrow md5 mergegraphs min mincol minrow mod modinv modpow '
    'nearby4 nearby8 neighbors neighbors4 neighbors8 neighborvals4 '
    'neighborvals8 nestedcmp nestedflat nodes not occurrences or ord padd '
    'padleft padright pcol pick pluck point popcount pow product prow '
    'pscale psub put random randomf range reachable record repeat repeats '
    'replace reverse root roots rotl rotr round row rows set setat shl shr '
    'sign sin size slice solve2x2 sort sparse split sqdist sqrt stack '
    'startswith subgraph sum take tan taxicab testbit text textjoin tobase '
    'tobin tofloat tohex toint tojson tolist tomap toset totext transpose '
    'trim trimprefix trimsuffix trunc tuple undirected union unique upper '
    'values weight weightof weightor weightsum windows with withchar words '
    'xor zip';

const weaveVerbs =
    'abs add air all allmarks and any area around4 around8 band base bend '
    'bendr bidx bind bisect blocks bnot bond bondr bor bot bound braid '
    'brink bxor carve cast cbrt ceil cell cells cellwise choices chunk '
    'churn circle clamp cleave clumped clumps col cols combos contains '
    'copies cos count couples covers cross crt crust cull cutend cutstart '
    'dec delve diff digit dirs4 dirs8 div divby divisors domain drop '
    'dropwhile dupe e earth earthen earths empty enclose ends enum eq even '
    'extent factors fire fires first floor flow foretell forget freq gcd '
    'gentle get glean group gt gte harvest has heal heartbits heartdigits '
    'hearten heartstone hex hexdist hexnear high highidx holding holds idx '
    'idxs inb inc index inf insert inter isalpha isdigit isinf isnan '
    'isprime isspace isuniq items join keys knots known kscale last lcm '
    'leap len like lines link log log10 log2 low lower lowidx lt lte '
    'mapvals mark marks max maxby md5 mdist meld member members mend merge '
    'mesh min minby minv mirror mod modpow most mul mulmod nan nb4 nb8 neg '
    'neq none not nth odd or ord otherwise overlapping overlaps padl padr '
    'pairs patches pattern peek perms pi pick pivot place plait pluck pop '
    'popcount pow primes priors prod prods push put rask reach remove '
    'repeat replace rescue round row rows same scan scour second seek '
    'seekidx settle sever shape shift shl shr sift siftidx siftr sign sin '
    'sited sites skim snag snare snares solve sort sortby span spanning '
    'spans spark spell spill spin split spread sqrt squeeze starts strands '
    'sub sum sums take takewhile tallied tallies tan taveren tend thread '
    'top tuck turn turns twist unbase under union uniq unravel unsnarl '
    'unwind upper vals warp water waters waygate web weft weld wheel width '
    'wind windows within words woven wrap';

const crustBuiltins =
    'abs all any at band bnot bool bor bxor chars combine combos contains '
    'copy deliver enumerate filter find findInts float freq gather gcd grid '
    'gridBounds heapPeek heapPop heapPush heapify idiv int ints join keys '
    'lcm lines list lower manhattan map max min neighbors4 neighbors8 '
    'newGrid pizzasort pop pow push rebox reduce replace reverse sauce '
    'scrape set setAt shared shl shr slices sortBy split sprinkle sqrt str '
    'strip sum topped trim tuple unbox upper values wrap wrapReplace '
    'wrapSlice zip';
