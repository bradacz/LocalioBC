"""Offline publication checks. Build in a temporary directory, never in the release tree."""
import hashlib
from html import unescape
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import urlsplit
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
ORIGIN = 'https://localiobc.mylocalio.com'
VERSION = '1.4.0'
DOWNLOAD = f'https://github.com/bradacz/LocalioBC/releases/download/v{VERSION}/LocalioBC-{VERSION}-universal.dmg'
ARTICLE = 'blog/localiobc-1-4-localiosound/'


def graph(page):
    raw = re.search(r'<script type="application/ld\+json">(.+?)</script>', page, re.S)
    return {entry['@type']: entry for entry in json.loads(raw[1])['@graph']}


class WebsiteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        project = Path(temp.name)
        cls.output = project / 'dist'
        source = project / 'public'
        shutil.copyfile(ROOT / 'build.py', project / 'build.py')
        shutil.copytree(ROOT / 'public', source, ignore=shutil.ignore_patterns('*.sb-*', '*.mp4'))
        cls.unpublished = ['header-anim.mp4.sb-example', 'secret.local.json', '.env', 'header-anim.mp4',
                           'account.png', 'draft.html', 'updates/signing-key.pem']
        for name in cls.unpublished:
            (source / name).write_text('must stay local')
        subprocess.run([sys.executable, project / 'build.py'], check=True)
        urls = ElementTree.parse(cls.output / 'sitemap.xml').findall('{*}url')
        cls.sitemap = {item.findtext('{*}loc'): {alt.get('hreflang'): alt.get('href')
                                                for alt in item.findall('{*}link')} for item in urls}

    def test_build_only_publishes_intended_files(self):
        for name in self.unpublished:
            self.assertFalse((self.output / name).exists(), name)
        self.assertEqual((self.output / 'updates/appcast.xml').read_bytes(),
                         (ROOT / 'public/updates/appcast.xml').read_bytes())
        self.assertEqual(hashlib.sha256((self.output / 'editor-preview.png').read_bytes()).hexdigest(),
                         'efc881c6bdc7fe96ee15f2772128f690444d71d5222c7c6b0fbeb965b2ea06db')

    def test_bilingual_pages_and_structured_data(self):
        js = (self.output / 'analytics.js').read_text()
        config = json.loads(re.search('const config = (.*?);', js)[1])
        self.assertEqual(set(self.sitemap), {ORIGIN + path for path in config['paths']})
        titles = set()
        descriptions = set()
        for url, languages in self.sitemap.items():
            with self.subTest(page=url):
                route = urlsplit(url).path
                page = (self.output / route.lstrip('/') / 'index.html').read_text()
                self.assertEqual(page.count('<h1>'), 1)
                self.assertIn(f'<link rel="canonical" href="{url}">', page)
                self.assertEqual(set(languages), {'en', 'cs', 'x-default'})
                self.assertEqual(languages['x-default'], languages['en'])
                for lang, link in languages.items():
                    self.assertIn(f'hreflang="{lang}" href="{link}"', page)
                    self.assertEqual(self.sitemap[link], languages)
                entities = graph(page)
                title = unescape(re.search(r'<title>(.*?)</title>', page)[1])
                description = unescape(re.search(r'name="description" content="(.*?)"', page)[1])
                self.assertEqual(title, entities['WebPage']['name'])
                self.assertEqual(description, entities['WebPage']['description'])
                titles.add(title)
                descriptions.add(description)
                if '/blog/' in route:
                    self.assertEqual(unescape(re.search(r'<h1>(.*?)</h1>', page)[1]),
                                     entities['BlogPosting']['headline'])
                for link in re.findall(r'(?:href|src)="(/[^"]*)"', page):
                    parsed = urlsplit(link)
                    file = self.output / parsed.path.lstrip('/')
                    if parsed.path.endswith('/'):
                        file = file / 'index.html'
                    self.assertTrue(file.is_file(), link)
                    if parsed.fragment:
                        self.assertIn(f'id="{parsed.fragment}"', file.read_text())
        self.assertEqual(len(titles), len(self.sitemap))
        self.assertEqual(len(descriptions), len(self.sitemap))

    def test_current_distributable_and_release_news(self):
        for prefix in ('', 'cs/'):
            root = self.output / prefix
            home = (root / 'index.html').read_text()
            info = graph(home)['SoftwareApplication']
            self.assertEqual(info['softwareVersion'], VERSION)
            self.assertEqual(info['downloadUrl'], DOWNLOAD)
            self.assertEqual(info['offers']['price'], '0')
            self.assertIn(f'href="/{prefix}{ARTICLE}"', home)
            article = (root / ARTICLE / 'index.html').read_text()
            self.assertIn(DOWNLOAD, article)
            self.assertIn(f'/{prefix}privacy/#localiosound', article)
            self.assertIn(f'/{prefix}{ARTICLE}', (root / 'support/index.html').read_text())
            self.assertIn('LocalioSound', (root / 'privacy/index.html').read_text())
        for path in self.output.rglob('*.html'):
            for url in re.findall(r'https://[^"\s]+?\.dmg', path.read_text()):
                self.assertEqual(url, DOWNLOAD, str(path))


if __name__ == '__main__':
    unittest.main()
