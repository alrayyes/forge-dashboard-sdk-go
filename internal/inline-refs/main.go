// Command inline-refs reads an OpenAPI document and writes it with every
// "$ref" that points inside a component schema replaced by a copy of its
// target, so oapi-codegen can read it. Usage: inline-refs IN OUT.
package main

import (
	"fmt"
	"os"

	"github.com/alrayyes/forge-dashboard-sdk-go/v21/internal/specinline"
)

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: inline-refs IN OUT")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, "inline-refs:", err)
		os.Exit(1)
	}
}

func run(in, out string) error {
	doc, err := os.ReadFile(in) //nolint:gosec // a build tool: the path is the caller's argument
	if err != nil {
		return fmt.Errorf("read spec: %w", err)
	}

	res, err := specinline.InlinePropertyRefs(doc)
	if err != nil {
		return fmt.Errorf("inline refs: %w", err)
	}

	if err := os.WriteFile(out, res, 0o600); err != nil { //nolint:gosec // a build tool: the path is the caller's argument
		return fmt.Errorf("write spec: %w", err)
	}

	return nil
}
