PEER = mlx_peer

PEER_FILES = \
	DaemonMain.swift \
	ClusterPeer.swift \
	ClusterLeader.swift \
	TCPMessage.swift

all: $(PEER)

$(PEER): $(PEER_FILES)
	swiftc $(PEER_FILES) -o $(PEER)

run: $(PEER)
	./$(PEER)

run-leader: $(PEER)
	./$(PEER) --leader

clean:
	rm -f $(PEER)

