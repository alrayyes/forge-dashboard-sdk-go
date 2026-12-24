package specinline_test

import (
	"testing"

	"github.com/alrayyes/forge-dashboard-sdk-go/v18/internal/specinline"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const spec = `openapi: 3.0.3
components:
  schemas:
    Dashboard:
      type: object
      properties:
        count:
          type: integer
          description: how many
        tags:
          type: array
          items:
            $ref: "#/components/schemas/Tag"
        alias:
          $ref: "#/components/schemas/Dashboard/properties/count"
    Tag:
      type: string
    Facts:
      type: object
      properties:
        count:
          $ref: "#/components/schemas/Dashboard/properties/count"
        tags:
          $ref: "#/components/schemas/Dashboard/properties/tags"
        alias:
          $ref: "#/components/schemas/Dashboard/properties/alias"
        tag:
          $ref: "#/components/schemas/Tag"
        described:
          $ref: "#/components/schemas/Dashboard/properties/count"
          description: overridden
`

func TestInlinePropertyRefs(t *testing.T) {
	out, err := specinline.InlinePropertyRefs([]byte(spec))
	require.NoError(t, err)
	got := string(out)

	assert.NotContains(t, got, "/properties/", "no property pointer survives")
	assert.Contains(t, got, `$ref: "#/components/schemas/Tag"`, "plain component refs are left alone")

	want := `        Facts:
            type: object
            properties:
                count:
                    type: integer
                    description: how many
                tags:
                    type: array
                    items:
                        $ref: "#/components/schemas/Tag"
                alias:
                    type: integer
                    description: how many
                tag:
                    $ref: "#/components/schemas/Tag"
                described:
                    type: integer
                    description: overridden
`
	assert.Contains(t, got, want)
}

func TestInlinePropertyRefsIsDeterministic(t *testing.T) {
	a, err := specinline.InlinePropertyRefs([]byte(spec))
	require.NoError(t, err)
	b, err := specinline.InlinePropertyRefs(a)
	require.NoError(t, err)
	assert.Equal(t, string(a), string(b), "a second pass changes nothing")
}

func TestInlinePropertyRefsRejectsCycles(t *testing.T) {
	_, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    A:
      properties:
        x:
          $ref: "#/components/schemas/A/properties/y"
        y:
          $ref: "#/components/schemas/A/properties/x"
`))
	require.ErrorIs(t, err, specinline.ErrCycle)
}

func TestInlinePropertyRefsRejectsDanglingPointer(t *testing.T) {
	_, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    A:
      properties:
        x:
          $ref: "#/components/schemas/A/properties/missing"
`))
	require.ErrorIs(t, err, specinline.ErrMissing)
}

func TestInlinePropertyRefsUnescapesPointerSegments(t *testing.T) {
	out, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    A:
      properties:
        a/b:
          type: integer
        c~d:
          type: string
        ~1:
          type: boolean
    B:
      properties:
        slash:
          $ref: "#/components/schemas/A/properties/a~1b"
        tilde:
          $ref: "#/components/schemas/A/properties/c~0d"
        literal:
          $ref: "#/components/schemas/A/properties/~01"
`))
	require.NoError(t, err)

	want := `                slash:
                    type: integer
                tilde:
                    type: string
                literal:
                    type: boolean
`
	assert.Contains(t, string(out), want)
}

func TestInlinePropertyRefsReachesRefsInsideSequences(t *testing.T) {
	out, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    A:
      properties:
        n:
          type: integer
    B:
      allOf:
        - $ref: "#/components/schemas/A/properties/n"
        - type: object
`))
	require.NoError(t, err)

	got := string(out)
	assert.NotContains(t, got, "/properties/n")
	assert.Contains(t, got, "allOf:\n                - type: integer\n                - type: object\n")
}

func TestInlinePropertyRefsRejectsNonObjectTarget(t *testing.T) {
	_, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    A:
      type: object
      properties:
        x:
          $ref: "#/components/schemas/A/type"
`))
	require.ErrorIs(t, err, specinline.ErrNotSchema)
}

func TestInlinePropertyRefsInlinesAnyRefBelowAComponent(t *testing.T) {
	out, err := specinline.InlinePropertyRefs([]byte(`components:
  schemas:
    Wrapper:
      items:
        type: string
    B:
      properties:
        x:
          $ref: "#/components/schemas/Wrapper/items"
        y:
          $ref: "#/components/schemas/Wrapper"
`))
	require.NoError(t, err)

	got := string(out)
	assert.NotContains(t, got, "Wrapper/items", "a ref one level below the component is inlined")
	assert.Contains(t, got, `$ref: "#/components/schemas/Wrapper"`, "a whole-component ref is kept")
}
