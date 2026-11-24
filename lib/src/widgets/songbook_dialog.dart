import 'package:flutter/material.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/lexicon/song_score.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/services/songbook.dart';
import 'package:talk2u/src/services/recording_library.dart';

class SongbookDialog extends StatefulWidget {
  const SongbookDialog({super.key, required this.book});
  final Songbook book;

  @override
  State<SongbookDialog> createState() => _SongbookDialogState();
}

class _SongbookDialogState extends State<SongbookDialog> {
  final _library = RecordingLibrary.instance;
  late final _load = Future.wait([widget.book.load(), _library.load()]);
  String _query = '';
  final _name = TextEditingController();
  final _notes = TextEditingController();
  var _adding = false, _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final strings = AppLocalizations.of(context);
    setState(() => _saving = true);
    try {
      await widget.book.add(_name.text, _notes.text);
      if (!mounted) return;
      _name.clear();
      _notes.clear();
      _adding = false;
      _error = null;
    } on FormatException {
      _error = widget.book.full
          ? strings.companionSongFull
          : strings.companionSongInvalid;
    } on Exception {
      _error = strings.companionSongStorageError;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _importRecording() async {
    final strings = AppLocalizations.of(context);
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _library.import();
    } on Exception {
      _error = strings.recordingImportFailed;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove(SongEntry song) async {
    final strings = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          strings.companionSongRemove(
            song.title(Localizations.localeOf(context).languageCode),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (song is RecordedTrack) {
        await _library.remove(song);
      } else {
        await widget.book.remove(song as SongScore);
      }
      _error = null;
    } on Exception {
      _error = strings.companionSongStorageError;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    Widget row(SongEntry song) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(song is RecordedTrack ? song.name : song.title(language)),
      subtitle: song is RecordedTrack && song.artist.isNotEmpty
          ? Text(song.artist)
          : null,
      leading: const Icon(Icons.play_arrow),
      trailing: builtInSongs.contains(song)
          ? null
          : IconButton(
              tooltip: strings.delete,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _remove(song),
            ),
      onTap: _saving
          ? null
          : () => Navigator.pop(context, CompanionPerformance.pick(song)),
    );
    return FutureBuilder<List<void>>(
      future: _load,
      builder: (context, state) {
        final ready =
            state.connectionState == ConnectionState.done && !state.hasError;
        final error = state.hasError
            ? strings.companionSongStorageError
            : _error;
        return AlertDialog(
          scrollable: true,
          title: Text(
            _adding ? strings.companionSongAdd : strings.companionSongbook,
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (state.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                if (_adding) ...[
                  TextField(
                    controller: _name,
                    maxLength: 64,
                    decoration: InputDecoration(
                      labelText: strings.companionSongName,
                    ),
                  ),
                  TextField(
                    controller: _notes,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 2048,
                    decoration: InputDecoration(
                      labelText: strings.companionSongNotes,
                    ),
                  ),
                  Text(strings.companionSongHelp),
                ] else if (state.connectionState == ConnectionState.done) ...[
                  if (_library.supported) ...[
                    TextField(
                      maxLength: 240,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: strings.recordingSearch,
                        counterText: '',
                      ),
                      onChanged: (query) =>
                          setState(() => _query = query.trim()),
                      onSubmitted: (query) {
                        if (!_saving && query.trim().isNotEmpty) {
                          Navigator.pop(
                            context,
                            CompanionPerformance.recording(query.trim()),
                          );
                        }
                      },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.library_music_outlined),
                      label: Text(strings.recordingImport),
                      onPressed: _saving ? null : _importRecording,
                    ),
                    if (_saving) const LinearProgressIndicator(),
                    if (_query.isNotEmpty)
                      TextButton.icon(
                        icon: const Icon(Icons.search),
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(
                                context,
                                CompanionPerformance.recording(_query),
                              ),
                        label: Text(strings.recordingFindSong),
                      ),
                    for (final song in _library.tracks.where(
                      (track) => songNameKey(
                        track.title(language),
                      ).contains(songNameKey(_query)),
                    ))
                      row(song),
                    ExpansionTile(
                      title: Text(strings.recordingMelodies),
                      children: [
                        for (final song in widget.book.songs) row(song),
                      ],
                    ),
                  ] else
                    for (final song in widget.book.songs) row(song),
                ],
                if (error != null)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving
                  ? null
                  : () {
                      if (_adding) {
                        setState(() {
                          _adding = false;
                          _error = null;
                        });
                      } else {
                        Navigator.pop(context);
                      }
                    },
              child: Text(_adding ? strings.cancel : strings.close),
            ),
            if (ready)
              TextButton(
                onPressed: _saving
                    ? null
                    : _adding
                    ? _save
                    : () => setState(() {
                        if (widget.book.full) {
                          _error = strings.companionSongFull;
                        } else {
                          _adding = true;
                          _error = null;
                        }
                      }),
                child: Text(
                  _adding
                      ? strings.companionSongSave
                      : strings.companionSongAdd,
                ),
              ),
          ],
        );
      },
    );
  }
}
