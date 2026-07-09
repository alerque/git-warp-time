cargo := require('cargo')
cargo-set-version := require('cargo-set-version')
gh := require('gh')
git := require('git')
gpg := require('gpg')
just := just_executable()
make := require('make')
rustfmt := require('rustfmt')
taplo := require('taplo')

set minimum-version := '1.55.0'

# By default Just will re-use the user's $SHELL. In order to make use of script
# rules and more advanced shell features we need a more predictable runtime
# environment. This setup is a little more strict than the default shell options
# to make sure we abort if a command in the middle of a job fails, etc.
set script-interpreter := ['zsh', '+o', 'nomatch', '-eu']
set shell := ['zsh', '+o', 'nomatch', '-ecu']

set default-list
set default-script
set positional-arguments
set unstable

nuke-n-pave:
    {{ git }} clean -dxff -e .husky -e target -e completions
    ./bootstrap.sh

dev-conf: nuke-n-pave
    ./configure --enable-developer-mode --enable-debug
    {{ make }}

rel-conf: nuke-n-pave
    ./configure --enable-developer-mode
    {{ make }}

[group('build')]
build:
    {{ make }} $0

[group('check')]
check:
    {{ make }} $0

[group('lint')]
lint:
    {{ make }} $0

perfect:
    {{ make }} build check lint

[group('format')]
restyle:
    {{ git }} ls-files '*.rs' '*.rs.in' | xargs {{ rustfmt }} +nightly
    {{ git }} ls-files '*.toml' | xargs {{ taplo }} format

[doc('Block execution if Git working tree isn’t pristine.')]
[private]
pristine:
    # Make sure Git's status cache is warmed up
    {{ git }} diff --shortstat
    # Ensure there are no changes in staging
    {{ git }} diff-index --quiet --cached HEAD || exit 1
    # Ensure there are no changes in the working tree
    {{ git }} diff-files --quiet || exit 1

[doc('Block execution if we don’t have access to private keys.')]
[private]
check-credentials:
    {{ gpg }} -a --sign > /dev/null <<< 'test'

[group('release')]
release semver: pristine check-credentials
    {{ cargo-set-version }} set-version {{ semver }}
    {{ taplo }} format Cargo.toml
    sed -i -e "/^git-warp-time =/s/\".*\"/\"${${:-{{ semver }}}%\.*}\"/" README.md
    sed -i -e "/image:/s/:v.*/:v{{ semver }}/" action.yml
    {{ make }} SEMVER={{ semver }} CHANGELOG.md git-warp-time-{{ semver }}.md -B
    {{ git }} add Cargo.{toml,lock} README.md CHANGELOG.md action.yml
    {{ git }} commit -m 'chore: Release v{{ semver }}'
    {{ git }} tag -s v{{ semver }} -F git-warp-time-{{ semver }}.md
    {{ just }} build
    {{ git }} diff-files --quiet || exit 1
    ./config.status && {{ make }}
    {{ git }} push --atomic origin master v{{ semver }}
    {{ cargo }} publish --locked

[group('release')]
post-release semver: check-credentials
    {{ gh }} release download v{{ semver }} --skip-existing
    ls git-warp-time-{{ semver }}.{tar.zst,zip} | xargs -n1 {{ gpg }} -a --detach-sign
    {{ gh }} release upload v{{ semver }} git-warp-time-{{ semver }}.{tar.zst,zip}.asc
