func make_connectivity_matrix(tb_hosts: [ThunderboltHost], uuid_reverse_index: [String: (Int, Int)]) -> [[Int]] {
    var connectivity: [[Int]] = []
    for (_, host) in tb_hosts.enumerated() {
        var c = Array(repeating: 0, count: tb_hosts.count)
        for p in host.ports {
            print("sdfsd")
            if p.connected_to == nil {
                continue
            }
            if uuid_reverse_index.keys.contains(p.connected_to!) {
                print("sdfsd")
                if let (j, _) = uuid_reverse_index[p.connected_to!] {
                    print("qq")

                    c[j] += 1
                }
            }
        }
        connectivity.append(c)
    }
    return connectivity
}

func extract_rings(connectivity: [[Int]]) -> [([Int], Int)] {
    var rings: [([Int], Int)] = []
    var existing_rings: Set<[Int]> = []
    let num_nodes: Int = connectivity.count

    func dfs(start_node: Int, node: Int, path: inout [Int], visited: inout Set<Int>) -> [[Int]] {
        var res: [[Int]] = []

        path.append(node)
        visited.insert(node)

        for j in 0..<num_nodes {
            if connectivity[node][j] <= 0 {
                continue
            }
            if j == start_node {
                res.append(path)
            }
            if !visited.contains(j) {
                // print("hi")
                let subRes = dfs(start_node: start_node, node: j, path: &path, visited: &visited)
                res.append(contentsOf: subRes)
            }

            path.popLast()
            visited.remove(node)
        }

        return res
    }

    for start in 0..<num_nodes {
        var path: [Int] = []
        var visited: Set<Int> = []
        for r in dfs(start_node: start, node: start, path: &path, visited: &visited) {
            var currMin: Int = Int.max
            for i in 0..<r.count {
                currMin = min(currMin, connectivity[r[i]][r[(i + 1) % r.count]])
            }
            let rkey = r.sorted()
            if !existing_rings.contains(rkey) {
                rings.append((rkey, currMin))
                existing_rings.insert(rkey)
            }
        }
    }

    return rings.sorted {
        $0.0.count > $1.0.count
    }
}
