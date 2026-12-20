#!/usr/bin/env python3
"""Build the static, consent-based product, support and privacy website."""
from pathlib import Path
from html.parser import HTMLParser
import shutil
from xml.etree import ElementTree
from urllib.parse import urlsplit, parse_qs
root = Path(__file__).resolve().parent
# Public referral URL verified in the owner's Bunny Affiliate dashboard.
affiliate = 'https://bunny.net?ref=gm93y8cppz'
parsed = urlsplit(affiliate)
assert parsed.scheme == 'https' and parsed.netloc == 'bunny.net'
assert parse_qs(parsed.query).get('ref', [''])[0], 'A verified affiliate reference is required'


class AffiliateLinks(HTMLParser):
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        hostname = urlsplit(attrs.get('href', '')).hostname if tag == 'a' else None
        bunny_host = hostname == 'bunny.net' or (hostname is not None and hostname.endswith('.bunny.net'))
        if tag == 'a' and (bunny_host or 'bunny-signup' in attrs.get('class', '').split()):
            assert attrs.get('href') == affiliate, 'Every public Bunny link must use the verified affiliate URL'
            assert 'sponsored' in attrs.get('rel', '').split(), 'Affiliate links must be disclosed to search engines'


# Only publish named assets and public routes. Local media, editor sidecars,
# account files and unscheduled HTML drafts must never enter a deployment.
source = root / 'public'
files = {
    '_headers', 'THIRD-PARTY-NOTICES.txt', 'robots.txt', 'sitemap.xml',
    'analytics.css', 'analytics.js', 'motion.js', 'style.css',
    'icon.png', 'bunny-logo.svg', 'flag-cz.svg', 'flag-gb.svg',
    'hero-cut-crop.webp', 'hero-cut-crop-600.webp', 'editor-preview.png',
    'article-bunny-delivery.svg', 'article-localiobc-workflow.svg',
    'updates/appcast.xml', '404.html', 'cs/404.html',
    'thank-you/index.html', 'cs/dekujeme/index.html',
}
sitemap = ElementTree.parse(source / 'sitemap.xml')
for loc in sitemap.findall('{*}url/{*}loc'):
    page = urlsplit(loc.text)
    if (page.scheme, page.netloc) != ('https', 'localiobc.mylocalio.com') or not page.path.endswith('/'):
        raise ValueError(f'Unexpected sitemap URL {loc.text}')
    files.add(page.path.lstrip('/') + 'index.html')

for name in files:
    path = source / name
    if not path.is_file() or path.resolve() != path or '..' in path.parts:
        raise ValueError(f'Missing file or unsafe public path {name}')
    if path.suffix == '.html':
        AffiliateLinks().feed(path.read_text())
output = root / 'dist'
if output.exists():
    shutil.rmtree(output)
for name in sorted(files):
    (output / name).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source / name, output / name)
print('Built website/dist')
