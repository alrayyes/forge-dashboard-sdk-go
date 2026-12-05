// Package specinline rewrites an OpenAPI document so oapi-codegen can read it.
//
// oapi-codegen follows a $ref that names a whole component
// ("#/components/schemas/Tag") but not one that points inside a schema
// ("#/components/schemas/Dashboard/properties/count"). forge-dashboard's
// BoardFacts schema is built from the second kind, so generation fails on it.
// InlinePropertyRefs replaces each such pointer with a copy of the schema it
// names. The spec itself stays untouched; only the generator's input changes.
package specinline

import (
	"bytes"
	"errors"
	"fmt"
	"slices"
	"strings"

	"go.yaml.in/yaml/v3"
)

// Errors InlinePropertyRefs wraps with the offending pointer.
var (
	ErrCycle     = errors.New("$ref cycle")
	ErrNotSchema = errors.New("$ref target is not a schema object")
	ErrMissing   = errors.New("$ref target not found")
)

// InlinePropertyRefs returns doc with every internal $ref that points below a
// component (more than "#/components/<section>/<name>") replaced by a copy of
// its target. Keys written next to the $ref win over the copied ones. Plain
// component refs are kept, and the output is stable across repeated runs.
func InlinePropertyRefs(doc []byte) ([]byte, error) {
	var root yaml.Node
	if err := yaml.Unmarshal(doc, &root); err != nil {
		return nil, fmt.Errorf("parse spec: %w", err)
	}
	if err := inline(&root, &root, nil); err != nil {
		return nil, err
	}
	var buf bytes.Buffer
	enc := yaml.NewEncoder(&buf)
	if err := enc.Encode(&root); err != nil {
		return nil, fmt.Errorf("encode spec: %w", err)
	}
	if err := enc.Close(); err != nil {
		return nil, fmt.Errorf("encode spec: %w", err)
	}

	return buf.Bytes(), nil
}

// inline walks n and resolves deep refs. chain holds the pointers being
// resolved so a ref loop is reported rather than followed forever.
func inline(root, n *yaml.Node, chain []string) error {
	switch n.Kind {
	case yaml.DocumentNode, yaml.SequenceNode:
		for _, c := range n.Content {
			if err := inline(root, c, chain); err != nil {
				return err
			}
		}
	case yaml.MappingNode:
		if ptr, idx := deepRef(n); idx >= 0 {
			return replace(root, n, ptr, idx, chain)
		}
		for i := 1; i < len(n.Content); i += 2 {
			if err := inline(root, n.Content[i], chain); err != nil {
				return err
			}
		}
	}

	return nil
}

// replace turns the mapping n, which holds a $ref at key index idx, into a
// copy of the target with n's other keys layered on top.
func replace(root, n *yaml.Node, ptr string, idx int, chain []string) error {
	if slices.Contains(chain, ptr) {
		return fmt.Errorf("%w through %s", ErrCycle, ptr)
	}
	target, err := resolve(root, ptr)
	if err != nil {
		return err
	}
	copied := deepCopy(target)
	if err := inline(root, copied, append(chain, ptr)); err != nil {
		return err
	}
	if copied.Kind != yaml.MappingNode {
		return fmt.Errorf("%w: %s", ErrNotSchema, ptr)
	}
	for i := 0; i < len(n.Content); i += 2 {
		if i == idx {
			continue
		}
		if err := inline(root, n.Content[i+1], chain); err != nil {
			return err
		}
		setKey(copied, n.Content[i], n.Content[i+1])
	}
	*n = *copied

	return nil
}

// deepRef reports a mapping's $ref when it points below a component.
func deepRef(n *yaml.Node) (string, int) {
	for i := 0; i+1 < len(n.Content); i += 2 {
		k, v := n.Content[i], n.Content[i+1]
		if k.Value != "$ref" || v.Kind != yaml.ScalarNode {
			continue
		}
		rest, ok := strings.CutPrefix(v.Value, "#/components/")
		if ok && len(strings.Split(rest, "/")) > 2 {
			return v.Value, i
		}
	}

	return "", -1
}

// resolve follows a "#/a/b/c" pointer from the document root.
func resolve(root *yaml.Node, ptr string) (*yaml.Node, error) {
	cur := root
	if cur.Kind == yaml.DocumentNode && len(cur.Content) > 0 {
		cur = cur.Content[0]
	}
	for raw := range strings.SplitSeq(strings.TrimPrefix(ptr, "#/"), "/") {
		seg := strings.NewReplacer("~1", "/", "~0", "~").Replace(raw)
		next, err := child(cur, seg)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", ptr, err)
		}
		cur = next
	}

	return cur, nil
}

func child(n *yaml.Node, seg string) (*yaml.Node, error) {
	if n.Kind != yaml.MappingNode {
		return nil, fmt.Errorf("%w: %q below a non-object", ErrMissing, seg)
	}
	for i := 0; i+1 < len(n.Content); i += 2 {
		if n.Content[i].Value == seg {
			return n.Content[i+1], nil
		}
	}

	return nil, fmt.Errorf("%w: missing %q", ErrMissing, seg)
}

func setKey(m, key, val *yaml.Node) {
	for i := 0; i+1 < len(m.Content); i += 2 {
		if m.Content[i].Value == key.Value {
			m.Content[i+1] = val

			return
		}
	}
	m.Content = append(m.Content, key, val)
}

func deepCopy(n *yaml.Node) *yaml.Node {
	c := *n
	c.Alias = nil
	c.Content = make([]*yaml.Node, len(n.Content))
	for i, ch := range n.Content {
		c.Content[i] = deepCopy(ch)
	}

	return &c
}
