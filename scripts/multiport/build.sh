#!/usr/bin/env bash
# Run on a Linux build host with .NET, Node, pnpm, libpcap, Docker and Buildx.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
revision=$(git rev-parse HEAD)
version=${1:-multiport-${revision:0:12}}
image="sibei/gzctf:$version"
export UseSkiaSharp=true
export VITE_APP_GIT_NAME=multiport VITE_APP_GIT_SHA="$revision"
export VITE_APP_BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Only committed files enter the build. Keep local configuration and kubeconfigs out of the image.
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/source" "$work/context/notices"
git archive "$revision" | tar -x -C "$work/source"
cd "$work/source/src"
(
    cd GZCTF/ClientApp
    pnpm install --frozen-lockfile
    node --test tests/ChallengePorts.test.mjs
    pnpm check
)
dotnet test GZCTF.Test -c Release -p:CollectCoverage=false
GZCTF_INTEGRATION_TEST_MODE=local dotnet test GZCTF.Integration.Test -c Release -p:CollectCoverage=false
player_tests='FullyQualifiedName~DynamicContainerChallenge_ShouldRetrieveFlagSuccessfully'
admin_tests='FullyQualifiedName~MultiPortTests|FullyQualifiedName~TestContainerOperations_ShouldRetrieveFlagSuccessfully'
run_container_tests() {
    GZCTF_INTEGRATION_TEST_MODE="$1" dotnet test GZCTF.Integration.Test -c Release --no-build \
        -p:CollectCoverage=false --filter "$2"
}
run_container_tests docker-direct "$player_tests|$admin_tests"
# Give each K3s group its own Testcontainers cluster on small build hosts.
run_container_tests k3s "$player_tests"
run_container_tests k3s "$admin_tests"

cd GZCTF
for arch in amd64 arm64; do
    rid=linux-musl-arm64
    if [[ "$arch" == amd64 ]]; then rid=linux-musl-x64; fi
    dotnet publish GZCTF.csproj -c Release -r "$rid" --no-self-contained \
        -o "$work/context/publish/$arch"
    test -s "$work/context/publish/$arch/wwwroot/index.html"
    test -s "$work/context/publish/$arch/libSkiaSharp.so"
done
cd "$work/source"
cp LICENSE.txt LICENSE_ADDENDUM.txt NOTICE PROPRIETARY_COMPONENTS.md TRADEMARKS.md license/*.txt "$work/context/notices/"
docker buildx build --platform linux/amd64,linux/arm64 --load --provenance=false \
    --build-arg REVISION="$revision" --build-arg VERSION="$version" --build-arg BUILD_TIME="$VITE_APP_BUILD_TIMESTAMP" \
    -f scripts/multiport/Dockerfile -t "$image" "$work/context"
echo "Built $image ($revision). Verify the upgrade on a test deployment before pushing."
