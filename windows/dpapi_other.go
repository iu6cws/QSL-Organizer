//go:build !windows

package main

func protect(d []byte) ([]byte, error)   { return d, nil }
func unprotect(d []byte) ([]byte, error) { return d, nil }
