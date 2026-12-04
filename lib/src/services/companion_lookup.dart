import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/lexicon/lookup_phrases.dart' as phrases;
import 'package:talk2u/src/prompts/companion_tool_prompt.dart';
import 'package:xml/xml.dart';

enum LookupKind { web, apps }

class CompanionLookup {
  const CompanionLookup(this.kind, this.query);
  final LookupKind kind;
  final String query;

  static bool requestsWrite(String text) => phrases.write.hasMatch(text.trim());

  static bool isCandidate(String text) =>
      fromUser(text) != null || candidateKind(text) != null;

  static LookupKind? candidateKind(String text) {
    if (text.length > 180 || phrases.negative.hasMatch(text)) return null;
    if (phrases.appInvitation.hasMatch(text)) return LookupKind.apps;
    if (phrases.webInvitation.hasMatch(text)) return LookupKind.web;
    return null;
  }

  static CompanionLookup? quotedWebQuery(String text) {
    if (!text.endsWith('"')) return null;
    final match = phrases.web.matchAsPrefix(text);
    if (match == null) return null;
    final argument = text.substring(match.end).trim();
    if (!argument.startsWith('"')) return null;
    try {
      final query = (jsonDecode(argument) as String).trim();
      if (query.isNotEmpty && query.length <= 120) {
        return CompanionLookup(LookupKind.web, query);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static Future<CompanionLookup?> resolve(
    String text,
    Future<String> Function(String instruction, String user)? infer,
  ) async {
    final direct = fromUser(text);
    if (direct != null) return direct;
    final scope = candidateKind(text);
    if (scope == null) return null;
    final allowed = scope == LookupKind.apps
        ? text
        : text
              .substring(phrases.webInvitation.firstMatch(text)!.end)
              .trim()
              .replaceFirst(phrases.leadingSearchVerb, '')
              .replaceFirst(phrases.requestEnding, '')
              .trim();
    if (allowed.isEmpty) return null;
    if (infer == null) {
      return scope == LookupKind.web && allowed.length <= 120
          ? CompanionLookup(scope, allowed)
          : null;
    }
    try {
      final raw = await infer(
        lookupIntentPrompt(apps: scope == LookupKind.apps),
        lookupUserPrompt(text, allowed),
      );
      final object = jsonDecode(raw.trim());
      if (object is! Map || object.length != 1) return null;
      final query = object['query'];
      if (query is! String ||
          query.trim().isEmpty ||
          query.length > 120 ||
          !allowed.contains(query)) {
        return null;
      }
      return CompanionLookup(scope, query.trim());
    } on Exception {
      return null;
    }
  }

  static CompanionLookup? fromUser(String text) {
    final value = text.trim().replaceFirst(RegExp(r'[。！？?!.\s]+$'), '');
    if (value.isEmpty ||
        value.length > 180 ||
        value.contains('\n') ||
        phrases.discussesSearch.hasMatch(value) ||
        phrases.negative.hasMatch(value)) {
      return null;
    }
    if (phrases.listApps.hasMatch(value)) {
      return const CompanionLookup(LookupKind.apps, '');
    }
    final app =
        phrases.installed.firstMatch(value) ??
        phrases.version.firstMatch(value);
    if (app != null) {
      final term = (app[1] ?? app[2] ?? app[3]!).trim();
      if (term.isNotEmpty && term.length <= 120) {
        return CompanionLookup(LookupKind.apps, term);
      }
    }
    final web = phrases.web.matchAsPrefix(value);
    if (web == null) return null;
    final term = value
        .substring(web.end)
        .replaceFirst(RegExp(r'^[:：\s]+'), '')
        .trim();
    if (term.length > 120) return null;
    return CompanionLookup(LookupKind.web, term);
  }

  Future<LookupEvidence> run({
    required bool disconnected,
    Stream<void>? cancellation,
  }) async {
    if (kind == LookupKind.web && query.isEmpty) {
      return LookupEvidence.message(AppStrings.current.lookupTopic);
    }
    if (kind == LookupKind.web && disconnected) {
      return LookupEvidence.message(AppStrings.current.lookupOffline);
    }
    try {
      if (kind == LookupKind.apps) {
        const channel = MethodChannel('talk2u/app_lookup');
        final data = await channel
            .invokeMapMethod<Object?, Object?>('findLauncherApps', {
              'query': query,
            })
            .timeout(const Duration(seconds: 5));
        final apps = data?['apps'];
        final matched = data?['matched'];
        if (apps is! List || matched is! int) {
          throw const FormatException('Missing app records');
        }
        if (apps.isEmpty) {
          return LookupEvidence.message(AppStrings.current.lookupNoApps);
        }
        return LookupEvidence(
          'Android launcher, $matched matching apps, first ${apps.length}: ${jsonEncode(apps)}',
          display: [
            AppStrings.current.agentAppMatches(matched),
            for (final app in apps.take(12))
              if (app case {'name': String name, 'version': String version})
                '- ${_plain(name)}${version.isEmpty ? '' : ' (${_plain(version)})'}',
          ].join('\n'),
        );
      }
      return await _search(cancellation);
    } on Exception {
      return LookupEvidence.message(
        kind == LookupKind.web
            ? AppStrings.current.lookupWebFailed
            : AppStrings.current.lookupAppsFailed,
      );
    }
  }

  Future<LookupEvidence> _search(Stream<void>? cancellation) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    final cancel = cancellation?.listen((_) => client.close(force: true));
    try {
      Future<LookupEvidence> fetchResults() async {
        // Build each request from the original query. Never follow a URL from
        // search results, model output, or an untrusted redirect.
        for (final host in ['www.bing.com', 'cn.bing.com']) {
          final request = await client.getUrl(
            Uri.https(host, '/search', {'format': 'rss', 'q': query}),
          );
          request.followRedirects = false;
          final response = await request.close();
          if (response.isRedirect && host == 'www.bing.com') continue;
          if (response.statusCode != HttpStatus.ok) {
            throw const HttpException('Search unavailable');
          }
          final body = BytesBuilder(copy: false);
          await for (final bytes in response) {
            if (body.length + bytes.length > 256 * 1024) {
              throw const FormatException('Oversized feed');
            }
            body.add(bytes);
          }
          return parseSearchResults(utf8.decode(body.takeBytes()));
        }
        throw const HttpException('Search unavailable');
      }

      return await fetchResults().timeout(const Duration(seconds: 9));
    } finally {
      client.close(force: true);
      await cancel?.cancel();
    }
  }

  static LookupEvidence parseSearchResults(String feed) {
    final channel = XmlDocument.parse(feed).rootElement.getElement('channel');
    if (channel == null) throw const FormatException('Missing search feed');
    final records = <Map<String, String>>[];
    final sources = <Uri>[];
    for (final item in channel.findElements('item').take(6)) {
      String field(String name, int limit) => String.fromCharCodes(
        (item.getElement(name)?.innerText.trim() ?? '').runes.take(limit),
      );
      final url = Uri.tryParse(field('link', 2048));
      final title = field('title', 100);
      if (url == null ||
          !{'http', 'https'}.contains(url.scheme) ||
          url.host.isEmpty ||
          url.userInfo.isNotEmpty ||
          title.isEmpty ||
          sources.contains(url)) {
        continue;
      }
      sources.add(url);
      records.add({
        'title': title,
        'domain': url.host,
        'snippet': field('description', 220),
      });
      if (sources.length == 3) break;
    }
    if (records.isEmpty) {
      return LookupEvidence.message(AppStrings.current.lookupNoPages);
    }
    return LookupEvidence(
      jsonEncode(records),
      sources: sources,
      display: [
        AppStrings.current.agentWebMatches,
        for (final record in records)
          '- ${_plain(record['title']!)} (${_plain(record['domain']!)})'
              '${record['snippet']!.isEmpty ? '' : ': ${_plain(record['snippet']!)}'}',
      ].join('\n'),
    );
  }

  static String _plain(String value) => value
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(
        RegExp(r'[!\[\]<>_*`~&\\]'),
        (match) => '\\${match[0]}',
      );
}

class LookupEvidence {
  const LookupEvidence(
    this.data, {
    required this.display,
    this.sources = const [],
  }) : message = null;
  const LookupEvidence.message(this.message)
    : data = '',
      sources = const [],
      display = '';
  final String data;
  final String display;
  final String? message;
  final List<Uri> sources;

  String get reply => withSources(message ?? display);

  String withSources(String text) => sources.isEmpty
      ? text
      : '$text\n\n${sources.map((uri) => '<$uri>').join('\n\n')}';
}
