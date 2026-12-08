require_relative "../config/environment"

def assert_equal(expected, actual, label)
  raise "#{label}: expected #{expected.inspect}, got #{actual.inspect}" unless expected == actual
  puts "  ok  #{label}"
end

# Slug and URL come from the filename, with the date stripped.
post = Post.all.find { |doc| doc.path == "_posts/2026-08-09-diagnose-a-bug.md" }
assert_equal("diagnose-a-bug", post.slug, "post slug from filename")
assert_equal("/diagnose-a-bug/", post.url, "post url")
assert_equal(Date.new(2026, 8, 9), post.date.to_date, "post date from filename")

# A front matter permalink wins over the filename.
override = Post.all.find { |doc| doc.path == "_posts/2024-05-04-tools.md" }
assert_equal("/tools-keyboard-shortcuts/", override.url, "post permalink override")

# A page with no permalink gets a trailing slash. See Page#url.
page = Page.all.find { |doc| doc.path == "ai.md" }
assert_equal("/ai/", page.url, "page url without permalink")

# A page with a permalink uses it verbatim.
uses_page = Page.all.find { |doc| doc.path == "uses.md" }
assert_equal("/uses/", uses_page.url, "page permalink override")

# 404.html keeps its extension.
not_found = Page.all.find { |doc| doc.path == "404.html" }
assert_equal("/404.html", not_found.url, "404 url")

# Slugs collide: tools.md and _posts/2024-05-04-tools.md both have the slug
# "tools", but different urls. Resolution must be by url, not slug, or one
# document shadows the other.
tools_page = Document.find_by_url("/tools/")
assert_equal("tools.md", tools_page.path, "resolve /tools/ to the page")

tools_post = Document.find_by_url("/tools-keyboard-shortcuts/")
assert_equal("_posts/2024-05-04-tools.md", tools_post.path, "resolve /tools-keyboard-shortcuts/ to the post")

# 404.html carries no trailing slash, so resolution must also try the path
# as given, not only the path with "/" appended.
not_found_by_url = Document.find_by_url("/404.html")
assert_equal("404.html", not_found_by_url.path, "resolve /404.html to the page")

# An excerpt in front matter wins.
declared = Post.all.find { |doc| doc.front_matter["excerpt"].present? }
assert_equal(declared.front_matter["excerpt"], declared.excerpt_source, "declared excerpt")

# Without one, Jekyll takes the first block delimited by a blank line.
# The expected value is a literal, and the post is named rather than
# searched for. Recomputing the split rule here, or picking "the first post
# without an excerpt", would make the assertion pass even when the rule is
# wrong.
derived = Post.all.find { |doc| doc.path == "_posts/2025-11-29-nextgen-erb-lint-caching.md" }
assert_equal(nil, derived.front_matter["excerpt"], "the fixture declares no excerpt")
assert_equal(
  "I recently submitted a [pull request](https://github.com/mattbrictson/nextgen/pull/178) to Matt Brictson's nextgen gem. ",
  derived.excerpt_source,
  "derived excerpt"
)

# Jekyll::Excerpt#extract_excerpt appends any markdown link reference
# definition ([ref]: url) from the rest of the body that the excerpt's
# own first paragraph actually references, and drops one it doesn't; the
# excerpt would otherwise reuse a reference-style link with no definition
# in reach (tag pages, feed.xml both render "[text][ref]" literally). No
# real post's first paragraph uses a reference-style link, so this is
# exercised with a synthetic body against Document#extract_excerpt
# directly (a private, state-free method: Document.allocate skips
# initialize since nothing here needs a real file on disk).
synthetic_body = <<~BODY.strip
  First paragraph with a [reference link][used].

  Second paragraph, not part of the excerpt.

  [used]: https://example.com/used
  [unused]: https://example.com/unused
BODY
synthetic_excerpt = Document.allocate.send(:extract_excerpt, synthetic_body)
assert_equal(
  "First paragraph with a [reference link][used].\n\n[used]: https://example.com/used",
  synthetic_excerpt,
  "derived excerpt carries a referenced link definition and drops an unreferenced one"
)

seo = Object.new.extend(SeoHelper)

# jekyll-seo-tag truncates the resolved description to
# description_max_words (100 by default) and appends a single "…" (not
# three dots) only when it actually cut something. The longest real
# description in this corpus is far under 100 words, so a synthetic string
# exercises the same private `snippet` method the description path calls.
long_description = (1..105).map { |n| "word#{n}" }.join(" ")
expected_snippet = "#{(1..100).map { |n| "word#{n}" }.join(" ")}…"
assert_equal(expected_snippet, seo.send(:snippet, long_description, 100),
             "long description truncates to 100 words with a single ellipsis")

short_description = "just a few words"
assert_equal(short_description, seo.send(:snippet, short_description, 100),
             "short description under the word limit is left untouched")

# A document's own front-matter author takes priority over the site author
# when resolving the json-ld author name (jekyll-seo-tag's
# AuthorDrop#author_hash). Both posts that declare one happen to share the
# site author's name, so this pins the resolved value as a regression
# guard rather than proving document-over-site precedence on its own; see
# json_ld_author_name's own comment for that rule.
authored_post = Post.all.find { |doc| doc.front_matter["author"] == "Robert Hopman" }
assert_equal("Robert Hopman", seo.send(:json_ld_author, authored_post)["name"],
             "json-ld author name for a post with its own front-matter author")

# Tag replaces _plugins/tag_pages.rb. A multi-word tag slugifies with a
# hyphen, same as Jekyll's Utils.slugify.
git_grep = Tag.find_by_slug("git-grep")
assert_equal("git grep", git_grep.name, "multi-word tag slug")

# "security" is declared only on iso-27001.md, a page, and on no post.
# Tag.all must still find it (tag_pages.rb generated a page for every tag
# on a post OR a page), but the /tags/ index only lists tags with a post
# (site.tags is posts only), so it must report zero posts here.
security = Tag.find_by_slug("security")
assert_equal([], security.posts, "a page-only tag has no posts")
assert_equal(["iso-27001.md"], security.pages.map(&:path), "a page-only tag still resolves its page")

# Two spellings of the same tag collapse to one Tag, keyed by slug, first
# spelling wins. No tag in the real corpus has two spellings, so an
# assertion pinned to Tag.all would pass even with the dedup logic
# removed; Tag.build_from is the exact code Tag.all calls, exercised here
# with synthetic documents so the rule is genuinely tested.
FakeTaggedDocument = Struct.new(:tags)
dedup_input = [
  FakeTaggedDocument.new(["Git Grep"]),
  FakeTaggedDocument.new(["git grep"]),
  FakeTaggedDocument.new(["Ruby"])
]
deduped = Tag.build_from(dedup_input)
assert_equal(2, deduped.size, "two spellings of one tag collapse to a single Tag")
assert_equal("Git Grep", deduped.find { |tag| tag.slug == "git-grep" }.name,
             "the first spelling encountered wins the dedup")

# Document.all (see Post.all/Page.all) memoises per class for the life of
# the process; ApplicationController resets that memo once per request in
# development. Pin the contract directly: two calls within the same
# "request" hand back the identical parsed instance, not two separate
# reads of the file from disk. Post.all itself always returns a new Array
# (it wraps Document.all in a sort_by.reverse), so the identity check is
# on an element, the thing that is actually expensive to reconstruct.
memoised_path = "_posts/2026-08-09-diagnose-a-bug.md"
first_call = Post.all.find { |doc| doc.path == memoised_path }
second_call = Post.all.find { |doc| doc.path == memoised_path }
assert_equal(true, first_call.equal?(second_call),
             "two Post.all calls hand back the identical document instance while memoised")

# Prove the identity check above is not a tautology (identity by
# coincidence). Mutate the memoised instance in place, exactly like a
# saved edit would produce, and confirm the mutation is visible on the
# next call too: without a reset, Post.all really is handing back the
# same object.
original_title = first_call.front_matter["title"]
first_call.front_matter["title"] = "MUTATED"
assert_equal("MUTATED", Post.all.find { |doc| doc.path == memoised_path }.front_matter["title"],
             "without a reset, Post.all keeps handing back the same (now mutated) instance")

# Post.reset_memo! is what ApplicationController calls once per request in
# development. After it, the next Post.all call reparses the file from
# disk: the in-memory mutation is gone, the real title is back, and the
# instance itself is a new one, not the mutated one restored in place.
Post.reset_memo!
restored = Post.all.find { |doc| doc.path == memoised_path }
assert_equal(original_title, restored.front_matter["title"],
             "Post.reset_memo! clears the memo: the next call reparses the file from disk")
assert_equal(false, first_call.equal?(restored),
             "the post after reset is a freshly parsed instance, not the mutated one restored in place")

# Document#word_count is what WordRangesController filters on (see
# Document#word_count and app/controllers/word_ranges_controller.rb).
# A wrong count ships silently unless it is pinned here directly. These are the counts
# captured from the real dev server before WORD_COUNT_CACHE existed;
# recomputing the split rule here would let a broken cache still pass.
# nextgen-erb-lint-caching was re-pinned on 2026-09-17 after its recap
# diagram went in: the caption and the alt text count as rendered words.
diagnose_a_bug = Post.all.find { |doc| doc.path == "_posts/2026-08-09-diagnose-a-bug.md" }
assert_equal(1218, diagnose_a_bug.word_count, "word count: diagnose-a-bug")

drawing_svg = Post.all.find { |doc| doc.path == "_posts/2026-05-31-drawing-open-circular-cycle-diagrams-in-svg.md" }
assert_equal(2391, drawing_svg.word_count, "word count: drawing-open-circular-cycle-diagrams-in-svg")

erb_lint_caching = Post.all.find { |doc| doc.path == "_posts/2025-11-29-nextgen-erb-lint-caching.md" }
assert_equal(304, erb_lint_caching.word_count, "word count: nextgen-erb-lint-caching")

ai_page = Page.all.find { |doc| doc.path == "ai.md" }
assert_equal(384, ai_page.word_count, "word count: ai.md")

iso_page = Page.all.find { |doc| doc.path == "iso-27001.md" }
assert_equal(3756, iso_page.word_count, "word count: iso-27001.md")

ruby_syntax_page = Page.all.find { |doc| doc.path == "ruby-syntax.md" }
assert_equal(22281, ruby_syntax_page.word_count, "word count: ruby-syntax.md")

# WORD_COUNT_CACHE is keyed by path AND mtime (see Document#word_count), so
# editing a file invalidates only that file's entry with no server
# restart. A real post is never touched to prove this: a temporary
# fixture file stands in, written and deleted here, under tmp/ (gitignored,
# outside _posts/ and Page.glob, so nothing else ever scans it).
require "fileutils"

temp_relative_path = "tmp/word_count_cache_test.md"
temp_full_path = Rails.root.join(temp_relative_path)
begin
  # tmp/ is gitignored and empty, so it does not exist in a fresh checkout.
  # CI failed here before this line was added.
  FileUtils.mkdir_p(File.dirname(temp_full_path))
  File.write(temp_full_path, "---\ntitle: Word Count Cache Test\n---\nOne two three four five.\n")
  first_count = Document.new(temp_relative_path).word_count
  assert_equal(5, first_count, "temporary fixture: initial word count")

  # A new Document instance mirrors what Post.reset_memo! hands back each
  # development request: a fresh parse of the same path. Without mtime
  # invalidation this would still read the first_count value from the
  # cache instead of recomputing.
  unchanged_reread = Document.new(temp_relative_path).word_count
  assert_equal(5, unchanged_reread, "temporary fixture: unchanged mtime reuses the cached count")

  File.write(temp_full_path, "---\ntitle: Word Count Cache Test\n---\nOne two three four five six seven.\n")
  FileUtils.touch(temp_full_path, mtime: Time.now + 5)

  changed_count = Document.new(temp_relative_path).word_count
  assert_equal(7, changed_count, "temporary fixture: a changed mtime invalidates the cache and recomputes")
ensure
  File.delete(temp_full_path) if File.exist?(temp_full_path)
end

# Pagefind indexes only the elements marked data-pagefind-body, and skips a
# page carrying none. That single attribute is what keeps the header, the
# footer, the sidebar, the tag pages and the archive out of the results, so
# it has to be on both branches of documents/show: a post's .post-content,
# and a page's otherwise unwrapped body.
post_html = ApplicationController.render(template: "documents/show", layout: false,
                                         assigns: { document: post })
assert_equal(true, post_html.include?("data-pagefind-body"), "a rendered post marks its body for pagefind")

page_html = ApplicationController.render(template: "documents/show", layout: false,
                                         assigns: { document: page })
assert_equal(true, page_html.include?("data-pagefind-body"), "a rendered page marks its body for pagefind")

# 404.html is a Page like any other, so without the sitemap flag it would
# rank in its own search results.
not_found_html = ApplicationController.render(template: "documents/show", layout: false,
                                              assigns: { document: not_found })
assert_equal(false, not_found_html.include?("data-pagefind-body"),
             "a page declaring sitemap: false stays out of the search index")

# og:image:width and og:image:height are hardcoded in SeoHelper, so they can
# drift from the file they describe the moment the image is re-exported. Read
# the real dimensions out of the PNG header (IHDR puts width at byte 16 and
# height at byte 20) and pin the constant to them.
image_path = Rails.root.join("public", Site.image.delete_prefix("/"))
declared = SeoHelper::SITE_IMAGE_SIZE
actual_width, actual_height = File.binread(image_path, 8, 16).unpack("N2")
assert_equal(declared[:width], actual_width, "og:image:width matches the real image")
assert_equal(declared[:height], actual_height, "og:image:height matches the real image")

# The "1.91:1" every platform doc quotes is their rounding of 1200x630, which
# is really 1.9048. Pin the actual ratio: drifting off it means a shared link
# gets cropped somewhere unpredictable on Facebook, LinkedIn and X alike.
assert_equal(1.9, (actual_width.to_f / actual_height).round(2), "the social image keeps the 1200x630 ratio")

# The archive's word filter is one static page per range (see
# WordRangesController), so a visit shows up in analytics on its own.
route = Rails.application.routes.recognize_path("/archive/short")
assert_equal("word_ranges", route[:controller], "/archive/short routes to the word ranges controller")
assert_equal("show", route[:action], "/archive/short routes to a show action")

status, _headers, body = Rails.application.call(Rack::MockRequest.env_for("/archive/short/", "HTTP_HOST" => "localhost"))
short_html = +""
body.each { |chunk| short_html << chunk }
body.close if body.respond_to?(:close)
assert_equal(200, status, "/archive/short/ renders")
short_posts = Post.all.select { |post| post.word_count < 400 }
assert_equal(true, short_html.include?("#{short_posts.size} of #{Post.all.size} posts"),
             "the short range page counts only posts under 400 words")
longest = Post.all.max_by(&:word_count)
assert_equal(false, short_html.include?(%(href="#{longest.url}")),
             "the longest post stays off the short range page")

status, _headers, body = Rails.application.call(Rack::MockRequest.env_for("/diagnose-a-bug/", "HTTP_HOST" => "localhost"))
telegram_html = +""
body.each { |chunk| telegram_html << chunk }
body.close if body.respond_to?(:close)
assert_equal(200, status, "a post renders")
assert_equal(1, telegram_html.scan(%(class="social-movement-follow")).size, "the post has one follow block")
follow_block = telegram_html[/<div class="social-movement-follow">.*?<\/div>/m]
assert_equal(true, follow_block.include?(%(href="https://t.me/roberthopman")), "the follow icons link to Telegram")
footer = telegram_html[/<footer.*<\/footer>/m]
assert_equal(true, footer.include?(%(href="https://t.me/roberthopman")), "the footer links to Telegram")
assert_equal(true, Site.config.dig("social", "links").include?("https://t.me/roberthopman"), "sameAs names Telegram")

def rendered(path)
  status, _headers, body = Rails.application.call(Rack::MockRequest.env_for(path, "HTTP_HOST" => "localhost"))
  html = +""
  body.each { |chunk| html << chunk }
  body.close if body.respond_to?(:close)
  [status, html]
end

edit_base = "https://github.com/roberthopman/roberthopman.github.io/edit/master/"
_status, comment_post_html = rendered("/diagnose-a-bug/")
assert_equal(true, comment_post_html.include?(%(href="#{edit_base}_posts/2026-08-09-diagnose-a-bug.md")),
             "a post invites a comment through a pull request on its own file")
_status, comment_page_html = rendered("/uses/")
assert_equal(true, comment_page_html.include?(%(href="#{edit_base}uses.md")),
             "a page invites a comment through a pull request on its own file")
_status, comment_author_html = rendered("/author/")
assert_equal(true, comment_author_html.include?("Start here"), "the author page renders its own content")
assert_equal(false, comment_author_html.include?(%(class="comment-invite")),
             "the author page has no comment invitation")
_status, comment_tools_html = rendered("/tools/")
assert_equal(true, comment_tools_html.include?(%(data-pagefind-body)), "the tools page renders its own content")
assert_equal(false, comment_tools_html.include?(%(class="comment-invite")),
             "the tools page has no comment invitation")
visible_comments_post = Post.new("_posts/2026-08-09-diagnose-a-bug.md")
visible_comments_html = DocumentsController.render(:show, assigns: { document: visible_comments_post }, layout: false)
assert_equal(true, visible_comments_html.include?(%(class="comment-invite")),
             "a post rendered without hide_comments keeps its comment invitation")
hidden_comments_post = Post.new("_posts/2026-08-09-diagnose-a-bug.md")
hidden_comments_post.front_matter["hide_comments"] = true
hidden_comments_html = DocumentsController.render(:show, assigns: { document: hidden_comments_post }, layout: false)
assert_equal(true, hidden_comments_html.include?(%(itemprop="articleBody")), "a post with hide_comments renders its own content")
assert_equal(false, hidden_comments_html.include?(%(class="comment-invite")),
             "a post with hide_comments has no comment invitation")
_status, comment_404_html = rendered("/404.html")
assert_equal(false, comment_404_html.include?(edit_base), "the 404 page has no comment invitation")
assert_equal(true, comment_post_html.include?("<h2>Comments <small>"), "a post without comments has a heading without a count")
assert_equal(false, comment_post_html.include?(%(class="comment-thread")), "a post without comments renders no thread")

commented = Document.allocate
commented.instance_variable_set(:@path, "_posts/2024-07-01-transactional-email-provider.md")
commented.instance_variable_set(:@front_matter, {
  "comments" => [
    { "author" => "jdevries", "date" => Date.new(2026, 9, 2), "body" => "Postmark support answers <b>fast</b>.",
      "replies" => [{ "author" => "roberthopman", "date" => Date.new(2026, 9, 3), "body" => "Same here." }] },
    { "author" => "mkowalski", "date" => Date.new(2026, 9, 20), "body" => "Lettermint?",
      "replies" => [
        { "author" => "tvandam", "date" => Date.new(2026, 9, 22), "body" => "First reply." },
        { "author" => "sarah-builds", "date" => Date.new(2026, 9, 23), "body" => "Second reply." }
      ] },
    { "author" => "sarah-builds", "date" => Date.new(2026, 10, 16), "body" => "Resend works well." }
  ]
})
thread_html = ApplicationController.render(partial: "shared/comment_invite", locals: { document: commented })
assert_equal(true, thread_html.include?("<h2>Comments (6) <small>"), "the heading counts comments and replies")
assert_equal(3, thread_html.scan(%(class="comment-thread")).size, "each comment opens its own thread")
assert_equal(3, thread_html.scan(%(class="comment comment--reply)).size, "replies sit inside their thread")
assert_equal(["1 reply", "2 replies", "No replies yet"], thread_html.scan(/<span>(\d+ repl\w+|No replies yet)<\/span>/).flatten,
             "each thread counts its own replies")
assert_equal(1, thread_html.scan(%(class="comment-author-badge")).size, "only the site author gets the Author badge")
assert_equal(true, thread_html.index("First reply.") < thread_html.index("Second reply."), "replies keep their order")
assert_equal(true, thread_html.include?(%(<time datetime="2026-09-02">2 Sep 2026</time>)), "a comment shows its date")
assert_equal(true, thread_html.include?("&lt;b&gt;fast&lt;/b&gt;"), "a comment body is escaped")
assert_equal(4, thread_html.scan(%(href="#{edit_base}_posts/2024-07-01-transactional-email-provider.md")).size,
             "each thread has a reply link to the edit page, next to the invite link")

puts "all document assertions passed"
