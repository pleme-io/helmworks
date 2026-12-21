package main

import (
	"encoding/json"
	"os"
)

func main() {
	doc := map[string]any{
		"terraform": map[string]any{
			"required_providers": map[string]any{
				"random": map[string]any{"source": "hashicorp/random"},
			},
		},
		"resource": map[string]any{
			"random_id": map[string]any{
				"go_dialect_smoke": map[string]any{"byte_length": 4},
			},
		},
	}
	if err := json.NewEncoder(os.Stdout).Encode(doc); err != nil {
		os.Exit(1)
	}
}
