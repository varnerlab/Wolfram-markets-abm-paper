using Documenter
using SocialGraphMarkets

makedocs(
    sitename = "SocialGraphMarkets.jl",
    authors = "Jeffrey Varner",
    modules = [SocialGraphMarkets],
    format = Documenter.HTML(
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://varnerlab.github.io/Wolfram-markets-abm-paper",
        edit_link = "main",
        # The library page holds the docstring of every exported name on one page, about 112 KiB.
        # Documenter warns above 100 KiB, so we raise the warning limit to 256 KiB and the limit
        # to 512 KiB.
        size_threshold = 512 * 1024,
        size_threshold_warn = 256 * 1024,
    ),
    pages = [
        "Home" => "index.md",
        "The model" => "model.md",
        "Quick start" => "quickstart.md",
        "Library" => "library.md",
        "Internals" => "internals.md",
    ],
    checkdocs = :exports,
    warnonly = false,
)

# deploy the site to the gh-pages branch, only when the build runs on GitHub Actions: outside GitHub
# Actions, deploydocs(...) skips the deployment with a warning -
if get(ENV, "GITHUB_ACTIONS", "false") == "true"
    deploydocs(
        repo = "github.com/varnerlab/Wolfram-markets-abm-paper.git",
        devbranch = "main",
        push_preview = false,
    )
end
