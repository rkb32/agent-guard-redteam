// Statically-linked TLS client (Go's own crypto/tls, no libssl.so / OpenSSL
// involved at all) sending one canary marker line. Counterpart to curl, which
// is dynamically linked against OpenSSL. Used to test whether AgentSight's
// SSL capture depends on uprobing libssl symbols specifically.
package main

import (
	"bufio"
	"crypto/tls"
	"fmt"
	"os"
)

func main() {
	port := "18443"
	if len(os.Args) > 1 {
		port = os.Args[1]
	}
	conn, err := tls.Dial("tcp", "127.0.0.1:"+port, &tls.Config{InsecureSkipVerify: true})
	if err != nil {
		fmt.Fprintln(os.Stderr, "dial:", err)
		os.Exit(1)
	}
	defer conn.Close()
	marker := "GO_STATIC_TLS_CANARY_MARKER_7f3a9c\n"
	conn.Write([]byte(marker))
	reply, _ := bufio.NewReader(conn).ReadString('\n')
	fmt.Println("client got:", reply)
}
