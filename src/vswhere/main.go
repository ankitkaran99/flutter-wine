package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	exe, err := os.Executable()
	if err != nil {
		os.Exit(1)
	}
	cfgPath := filepath.Join(filepath.Dir(exe), "vswhere.json")
	raw, err := os.ReadFile(cfgPath)
	if err != nil {
		fmt.Fprintf(os.Stderr, "vswhere: failed to read %s: %v\n", cfgPath, err)
		os.Exit(1)
	}

	var format string
	var property string
	args := os.Args[1:]
	for i := 0; i < len(args); i++ {
		switch strings.ToLower(args[i]) {
		case "-format":
			if i+1 < len(args) {
				format = strings.ToLower(args[i+1])
				i++
			}
		case "-property":
			if i+1 < len(args) {
				property = args[i+1]
				i++
			}
		}
	}

	if format == "json" {
		os.Stdout.Write(raw)
		if len(raw) == 0 || raw[len(raw)-1] != '\n' {
			fmt.Println()
		}
		return
	}

	var items []map[string]any
	if err := json.Unmarshal(raw, &items); err != nil || len(items) == 0 {
		return
	}

	if property != "" {
		if v, ok := items[0][property]; ok && v != nil {
			fmt.Println(v)
		}
		return
	}

	for _, k := range []string{"instanceId", "installationName", "installationPath", "installationVersion", "displayName"} {
		if v, ok := items[0][k]; ok && v != nil {
			fmt.Printf("%s: %v\n", k, v)
		}
	}
}
