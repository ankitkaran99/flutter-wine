package main

import (
	"archive/zip"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func main() {
	if len(os.Args) < 3 || strings.ToLower(os.Args[1]) != "install" {
		fmt.Fprintln(os.Stderr, "Usage: nuget install <pkg> -Version <ver> [-ExcludeVersion] -OutputDirectory <dir>")
		os.Exit(1)
	}

	pkg := os.Args[2]
	var version string
	outDir := "."
	excludeVersion := false

	for i := 3; i < len(os.Args); i++ {
		switch strings.ToLower(os.Args[i]) {
		case "-version":
			if i+1 < len(os.Args) {
				version = os.Args[i+1]
				i++
			}
		case "-outputdirectory":
			if i+1 < len(os.Args) {
				outDir = os.Args[i+1]
				i++
			}
		case "-excludeversion":
			excludeVersion = true
		}
	}

	if version == "" {
		fmt.Fprintln(os.Stderr, "Missing -Version")
		os.Exit(1)
	}

	exe, err := os.Executable()
	if err != nil {
		fmt.Fprintf(os.Stderr, "Failed to resolve executable path: %v\n", err)
		os.Exit(1)
	}
	cacheDir := filepath.Join(filepath.Dir(exe), "cache")
	_ = os.MkdirAll(cacheDir, 0755)

	pkgLower := strings.ToLower(pkg)
	verLower := strings.ToLower(version)
	nupkgPath := filepath.Join(cacheDir, fmt.Sprintf("%s.%s.nupkg", pkgLower, verLower))

	if _, err := os.Stat(nupkgPath); err != nil {
		u := fmt.Sprintf("https://api.nuget.org/v3-flatcontainer/%s/%s/%s.%s.nupkg", pkgLower, verLower, pkgLower, verLower)
		client := &http.Client{Timeout: 5 * time.Minute}
		resp, err := client.Get(u)
		if err != nil {
			fmt.Fprintf(os.Stderr, "Download failed %s: %v\n", u, err)
			os.Exit(1)
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			fmt.Fprintf(os.Stderr, "Download failed %s: HTTP %d\n", u, resp.StatusCode)
			os.Exit(1)
		}
		tmpPath := nupkgPath + ".tmp"
		f, err := os.Create(tmpPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "Create cache failed: %v\n", err)
			os.Exit(1)
		}
		_, copyErr := io.Copy(f, resp.Body)
		closeErr := f.Close()
		if copyErr != nil || closeErr != nil {
			_ = os.Remove(tmpPath)
			fmt.Fprintf(os.Stderr, "Write cache failed: %v\n", copyErr)
			os.Exit(1)
		}
		if err := os.Rename(tmpPath, nupkgPath); err != nil {
			_ = os.Remove(tmpPath)
			fmt.Fprintf(os.Stderr, "Rename cache failed: %v\n", err)
			os.Exit(1)
		}
	}

	targetName := pkg + "." + version
	if excludeVersion {
		targetName = pkg
	}
	destDir := filepath.Join(outDir, targetName)
	if err := unzip(nupkgPath, destDir); err != nil {
		fmt.Fprintf(os.Stderr, "Unzip failed: %v\n", err)
		os.Exit(1)
	}
	fmt.Printf("Installed %s %s to %s\n", pkg, version, destDir)
}

func unzip(src, dest string) error {
	r, err := zip.OpenReader(src)
	if err != nil {
		return err
	}
	defer r.Close()

	cleanDest := filepath.Clean(dest)
	for _, f := range r.File {
		decoded, err := url.PathUnescape(f.Name)
		if err != nil {
			decoded = f.Name
		}
		rel := filepath.FromSlash(decoded)
		fpath := filepath.Join(cleanDest, rel)
		if !strings.HasPrefix(fpath, cleanDest+string(os.PathSeparator)) && fpath != cleanDest {
			return fmt.Errorf("illegal zip entry path: %s", f.Name)
		}
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(fpath, 0755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(fpath), 0755); err != nil {
			return err
		}
		outFile, err := os.OpenFile(fpath, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0644)
		if err != nil {
			return err
		}
		rc, err := f.Open()
		if err != nil {
			outFile.Close()
			return err
		}
		_, err = io.Copy(outFile, rc)
		outFile.Close()
		rc.Close()
		if err != nil {
			return err
		}
	}
	return nil
}
