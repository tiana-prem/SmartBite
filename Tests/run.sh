#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
swiftc -module-cache-path "$build_dir/cache" SmartBite/RecipeService.swift SmartBite/RecipeProvider.swift SmartBite/EdamamProvider.swift SmartBite/RecipeDiscovery.swift Tests/main.swift -o "$build_dir/recipe-tests"
"$build_dir/recipe-tests"
