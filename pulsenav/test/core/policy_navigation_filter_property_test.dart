import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/policy_navigation_filter.dart';

const _allowedHosts = ['pulse-nav.web.app', 'pulse-nav.firebaseapp.com'];

// Hosts that must be denied: subdomains, superstrings, substrings, other hosts.
const _deniedHosts = [
  'pulse-nav.web.app.evil.example',
  'pulse-nav.firebaseapp.com.evil.example',
  'evilpulse-nav.web.app',
  'evilpulse-nav.firebaseapp.com',
  'www.pulse-nav.web.app',
  'sub.pulse-nav.firebaseapp.com',
  'pulse-nav.web.app.',
  'pulse-nav.web',
  'web.app',
  'example.com',
  'localhost',
  '127.0.0.1',
];

const _deniedSchemes = [
  'http',
  'javascript',
  'file',
  'intent',
  'mailto',
  'ftp',
  'data',
  'content',
  'HTTP',
  'about',
];

const _paths = ['', '/', '/privacy', '/terms', '/a/b?x=1', '/?q=1#frag'];

void main() {
  // Feature: incoming-message-reader, Property 22: Policy navigation filter
  // allow-list.
  // **Validates: Requirements 23.8, 23.9**
  property('https with an exactly matching host is allowed', () {
    forAll(
      combine3(
        constantFrom(_allowedHosts),
        constantFrom(_paths),
        constantFrom(['', ':443', ':8443']),
      ),
      (t) {
        final (host, path, port) = t;
        expect(
          PolicyNavigationFilter.decide('https://$host$port$path'),
          equals(PolicyNavDecision.allow),
        );
      },
      maxExamples: 100,
    );
  });

  property('upper-case allowed hosts match (hostnames are case-insensitive)', () {
    forAll(
      combine2(constantFrom(_allowedHosts), constantFrom(_paths)),
      (t) {
        final (host, path) = t;
        expect(
          PolicyNavigationFilter.decide('https://${host.toUpperCase()}$path'),
          equals(PolicyNavDecision.allow),
        );
      },
      maxExamples: 100,
    );
  });

  property('https with any other host is denied', () {
    forAll(
      combine3(
        constantFrom(_deniedHosts),
        constantFrom(_paths),
        constantFrom(['', ':8443']),
      ),
      (t) {
        final (host, path, port) = t;
        expect(
          PolicyNavigationFilter.decide('https://$host$port$path'),
          equals(PolicyNavDecision.deny),
        );
      },
      maxExamples: 100,
    );
  });

  property('a non-https scheme is denied for every host', () {
    forAll(
      combine3(
        constantFrom(_deniedSchemes),
        constantFrom([..._allowedHosts, ..._deniedHosts]),
        constantFrom(_paths),
      ),
      (t) {
        final (scheme, host, path) = t;
        expect(
          PolicyNavigationFilter.decide('$scheme://$host$path'),
          equals(PolicyNavDecision.deny),
        );
      },
      maxExamples: 100,
    );
  });

  property('opaque scheme URLs and arbitrary strings that embed an allowed host are denied', () {
    forAll(
      combine2(
        constantFrom(['javascript:', 'mailto:', 'intent:', 'file:', 'data:']),
        constantFrom(_allowedHosts),
      ),
      (t) {
        final (scheme, host) = t;
        expect(
          PolicyNavigationFilter.decide('$scheme//$host/privacy'),
          equals(PolicyNavDecision.deny),
        );
        expect(
          PolicyNavigationFilter.decide('$scheme$host'),
          equals(PolicyNavDecision.deny),
        );
        expect(
          PolicyNavigationFilter.decide('https://evil.example/?u=https://$host/'),
          equals(PolicyNavDecision.deny),
        );
        expect(
          PolicyNavigationFilter.decide('https://$host@evil.example/'),
          equals(PolicyNavDecision.deny),
        );
      },
      maxExamples: 100,
    );
  });

  property('arbitrary strings never throw and are denied unless https to an allowed host', () {
    forAll(
      string(maxLength: 40),
      (s) {
        final decision = PolicyNavigationFilter.decide(s);
        final uri = Uri.tryParse(s);
        final shouldAllow = uri != null &&
            uri.scheme == 'https' &&
            _allowedHosts.contains(uri.host);
        expect(
          decision,
          equals(shouldAllow ? PolicyNavDecision.allow : PolicyNavDecision.deny),
        );
      },
      maxExamples: 100,
    );
  });
}
