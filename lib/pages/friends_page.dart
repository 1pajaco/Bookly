import 'dart:async';

import 'package:flutter/material.dart';

import '../models/friend.dart';
import '../services/friend_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/responsive_shell.dart';

/// Friends, incoming & sent requests, and reader search.
///
/// Backend wiring (aligned with docs/DATA_MODEL.md):
/// - Search queries `users.usernameLower` (never `email`).
/// - Friend requests use sorted-pair IDs `{minUid}_{maxUid}` in `friendRequests`.
/// - Accepted friendships live in `users/{uid}/friends/{friendUid}`.
/// - Friend reading details respect `users/{uid}.shareActivity`.
class FriendsPage extends StatefulWidget {
  final bool embedded;
  final String? currentUserId;
  final List<FriendProfile>? friends;
  final List<FriendProfile>? incomingRequests;
  final List<FriendProfile>? outgoingRequests;
  final List<FriendProfile>? discoverableUsers;
  final ValueChanged<String>? onSearchChanged;
  final Future<List<FriendProfile>> Function(String query)? onSearchReaders;
  final Future<void> Function(String targetUid)? onSendRequest;
  final Future<void> Function(String targetUid)? onAcceptRequest;
  final Future<void> Function(String targetUid)? onDeclineRequest;
  final Future<void> Function(String targetUid)? onCancelRequest;
  final Future<void> Function(String targetUid)? onRemoveFriend;
  final Future<FriendBooksSnapshot> Function(String friendUid)? onLoadFriendBooks;

  const FriendsPage({
    super.key,
    this.embedded = false,
    this.currentUserId,
    this.friends,
    this.incomingRequests,
    this.outgoingRequests,
    this.discoverableUsers,
    this.onSearchChanged,
    this.onSearchReaders,
    this.onSendRequest,
    this.onAcceptRequest,
    this.onDeclineRequest,
    this.onCancelRequest,
    this.onRemoveFriend,
    this.onLoadFriendBooks,
  });

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';

  late List<FriendProfile> _friends = List.of(widget.friends ?? const []);
  late List<FriendProfile> _incomingRequests = List.of(
    widget.incomingRequests ?? const [],
  );
  late List<FriendProfile> _outgoingRequests = List.of(
    widget.outgoingRequests ?? const [],
  );
  late List<FriendProfile> _discoverableUsers = List.of(
    widget.discoverableUsers ?? const [],
  );

  bool _loading = false;
  bool _searching = false;
  String? _loadError;

  StreamSubscription<List<FriendProfile>>? _friendsSub;
  StreamSubscription<List<FriendProfile>>? _incomingSub;
  StreamSubscription<List<FriendProfile>>? _outgoingSub;
  bool _friendsReady = false;
  bool _incomingReady = false;
  bool _outgoingReady = false;

  bool get _useLiveData =>
      widget.currentUserId != null &&
      widget.currentUserId!.isNotEmpty &&
      widget.friends == null &&
      widget.incomingRequests == null &&
      widget.outgoingRequests == null;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (_useLiveData) {
      _startLiveSync();
    }
  }

  @override
  void didUpdateWidget(FriendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentUserId != oldWidget.currentUserId && _useLiveData) {
      _startLiveSync();
      return;
    }
    if (!identical(widget.friends, oldWidget.friends)) {
      _friends = List.of(widget.friends ?? const []);
    }
    if (!identical(widget.incomingRequests, oldWidget.incomingRequests)) {
      _incomingRequests = List.of(widget.incomingRequests ?? const []);
    }
    if (!identical(widget.outgoingRequests, oldWidget.outgoingRequests)) {
      _outgoingRequests = List.of(widget.outgoingRequests ?? const []);
    }
    if (!identical(widget.discoverableUsers, oldWidget.discoverableUsers)) {
      _discoverableUsers = List.of(widget.discoverableUsers ?? const []);
    }
  }

  @override
  void dispose() {
    _cancelSubscriptions();
    _searchDebounce?.cancel();
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _cancelSubscriptions() {
    _friendsSub?.cancel();
    _incomingSub?.cancel();
    _outgoingSub?.cancel();
    _friendsSub = null;
    _incomingSub = null;
    _outgoingSub = null;
  }

  void _startLiveSync() {
    _cancelSubscriptions();
    final uid = widget.currentUserId;
    if (uid == null || uid.isEmpty) return;

    setState(() {
      _loading = true;
      _loadError = null;
      _friendsReady = false;
      _incomingReady = false;
      _outgoingReady = false;
    });

    void markReady() {
      if (_friendsReady && _incomingReady && _outgoingReady && _loading) {
        setState(() => _loading = false);
      }
    }

    void handleStreamError(String label, Object error) {
      debugPrint('FriendsPage $label stream error: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not load friends. Please try again.';
      });
    }

    _friendsSub = FriendService.watchFriends(uid).listen(
      (friends) {
        if (!mounted) return;
        setState(() {
          _friends = friends;
          _friendsReady = true;
          _loadError = null;
        });
        markReady();
      },
      onError: (Object e) {
        _friendsReady = true;
        handleStreamError('friends', e);
      },
    );

    _incomingSub = FriendService.watchIncomingRequests(uid).listen(
      (incoming) {
        if (!mounted) return;
        setState(() {
          _incomingRequests = incoming;
          _incomingReady = true;
        });
        markReady();
      },
      onError: (Object e) {
        _incomingReady = true;
        handleStreamError('incoming requests', e);
      },
    );

    _outgoingSub = FriendService.watchOutgoingRequests(uid).listen(
      (outgoing) {
        if (!mounted) return;
        setState(() {
          _outgoingRequests = outgoing;
          _outgoingReady = true;
        });
        markReady();
      },
      onError: (Object e) {
        _outgoingReady = true;
        handleStreamError('sent requests', e);
      },
    );

    _performSearch(_query);
  }

  Future<void> _loadAll() async {
    _startLiveSync();
  }

  Future<void> _run(
    Future<void> Function(String)? callback,
    String uid,
    VoidCallback undo, {
    VoidCallback? onGone,
    String? successMessage,
  }) async {
    try {
      await callback?.call(uid);
      if (!mounted) return;
      if (successMessage != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(successMessage)));
      }
    } catch (e) {
      if (!mounted) return;
      final isGone =
          e is StateError && e.message.toLowerCase().contains('no longer');
      setState(isGone ? (onGone ?? () {}) : undo);
      final msg = e is StateError
          ? e.message
          : 'That did not save. Try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _removeFriend(FriendProfile friend) {
    final index = _friends.indexOf(friend);
    setState(() => _friends.remove(friend));
    _run(
      widget.onRemoveFriend,
      friend.uid,
      () => _friends.insert(index.clamp(0, _friends.length), friend),
      successMessage: 'Removed ${friend.displayName} from friends.',
    );
  }

  void _accept(FriendProfile request) {
    final index = _incomingRequests.indexWhere((r) => r.uid == request.uid);
    setState(() {
      _incomingRequests.removeWhere((r) => r.uid == request.uid);
      if (!_friends.any((f) => f.uid == request.uid)) {
        _friends.add(request);
      }
    });
    _run(
      widget.onAcceptRequest,
      request.uid,
      () {
        _friends.removeWhere((f) => f.uid == request.uid);
        if (index >= 0) {
          _incomingRequests.insert(
            index.clamp(0, _incomingRequests.length),
            request,
          );
        } else {
          _incomingRequests.add(request);
        }
      },
      onGone: () => _friends.removeWhere((f) => f.uid == request.uid),
      successMessage: 'You and ${request.displayName} are now friends.',
    );
  }

  void _decline(FriendProfile request) {
    final index = _incomingRequests.indexOf(request);
    setState(() => _incomingRequests.remove(request));
    _run(
      widget.onDeclineRequest,
      request.uid,
      () => _incomingRequests.insert(
        index.clamp(0, _incomingRequests.length),
        request,
      ),
    );
  }

  void _cancelRequest(FriendProfile target) {
    final index = _outgoingRequests.indexOf(target);
    setState(() => _outgoingRequests.remove(target));
    _run(
      widget.onCancelRequest,
      target.uid,
      () => _outgoingRequests.insert(
        index.clamp(0, _outgoingRequests.length),
        target,
      ),
      successMessage: 'Cancelled request to ${target.displayName}.',
    );
  }

  void _sendRequest(FriendProfile user) {
    setState(() {
      if (!_outgoingRequests.any((r) => r.uid == user.uid)) {
        _outgoingRequests.add(user);
      }
    });
    _run(
      widget.onSendRequest,
      user.uid,
      () => _outgoingRequests.removeWhere((r) => r.uid == user.uid),
      successMessage: 'Friend request sent to ${user.displayName}.',
    );
  }

  void _setQuery(String value) {
    final normalized = value.trim().toLowerCase();
    setState(() => _query = normalized);
    widget.onSearchChanged?.call(normalized);

    if (widget.onSearchReaders != null || _useLiveData) {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 250), () {
        _performSearch(normalized);
      });
    }
  }

  Future<void> _performSearch(String query) async {
    setState(() => _searching = true);
    try {
      final results = widget.onSearchReaders != null
          ? await widget.onSearchReaders!(query)
          : await FriendService.searchReaders(
              currentUid: widget.currentUserId!,
              query: query,
            );
      if (!mounted || _query != query) return;
      setState(() {
        _discoverableUsers = results;
        _searching = false;
      });
    } catch (e) {
      debugPrint('FriendsPage search failed: $e');
      if (!mounted) return;
      setState(() {
        _searching = false;
        _loadError = 'Search failed. Try again.';
      });
    }
  }

  void _openFriendBooks(FriendProfile friend) {
    final loader = widget.onLoadFriendBooks ?? FriendService.getFriendBooks;
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);

    if (isDesktop) {
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
            child: _FriendBooksSheet(
              friend: friend,
              future: loader(friend.uid),
              onClose: () => Navigator.pop(ctx),
            ),
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (context, scrollController) => _FriendBooksSheet(
            friend: friend,
            future: loader(friend.uid),
            scrollController: scrollController,
            onClose: () => Navigator.pop(ctx),
          ),
        ),
      );
    }
  }

  Widget _avatar(String name) =>
      CircleAvatar(child: Text(name.isEmpty ? '?' : name[0].toUpperCase()));

  Widget _narrow(Widget child) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);

    final content = Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TabBar(
                controller: _tabController,
                isScrollable: !isDesktop,
                tabAlignment: isDesktop
                    ? TabAlignment.fill
                    : TabAlignment.center,
                tabs: [
                  Tab(text: 'Friends (${_friends.length})'),
                  Tab(text: 'Requests (${_incomingRequests.length})'),
                  const Tab(text: 'Find Readers'),
                ],
              ),
            ),
            if (_useLiveData)
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: _loading ? null : _loadAll,
              ),
          ],
        ),
        if (_loadError != null)
          MaterialBanner(
            content: Text(_loadError!),
            actions: [
              TextButton(onPressed: _loadAll, child: const Text('Retry')),
            ],
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildFriends(isDesktop),
                    _buildRequests(),
                    _buildSearch(),
                  ],
                ),
        ),
      ],
    );

    if (widget.embedded) return content;

    return Scaffold(
      appBar: AppBar(title: const Text('Friends & Community')),
      body: content,
    );
  }

  Widget _buildFriends(bool isDesktop) {
    if (_friends.isEmpty) {
      return const Center(
        child: Text('No friends added yet. Search readers to connect!'),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isDesktop ? 360 : 600,
        mainAxisExtent: 112,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _friends.length,
      itemBuilder: (context, index) {
        final friend = _friends[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openFriendBooks(friend),
            child: Center(
              child: ListTile(
                leading: _avatar(friend.displayName),
                title: Text(
                  friend.displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '@${friend.usernameLower}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Remove friend',
                  icon: const Icon(Icons.person_remove_outlined),
                  onPressed: () => _removeFriend(friend),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRequests() {
    if (_incomingRequests.isEmpty && _outgoingRequests.isEmpty) {
      return const Center(child: Text('No pending friend requests.'));
    }

    final theme = Theme.of(context);
    final sectionStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.bold,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return _narrow(
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_incomingRequests.isNotEmpty) ...[
            Text('Incoming (${_incomingRequests.length})', style: sectionStyle),
            const SizedBox(height: 8),
            for (final request in _incomingRequests)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _avatar(request.displayName),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                request.displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FilledButton(
                              onPressed: () => _accept(request),
                              child: const Text('Accept'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => _decline(request),
                              child: const Text('Decline'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          if (_incomingRequests.isNotEmpty && _outgoingRequests.isNotEmpty)
            const SizedBox(height: 16),
          if (_outgoingRequests.isNotEmpty) ...[
            Text('Sent (${_outgoingRequests.length})', style: sectionStyle),
            const SizedBox(height: 8),
            for (final request in _outgoingRequests)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: _avatar(request.displayName),
                    title: Text(
                      request.displayName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Pending response'),
                    trailing: OutlinedButton(
                      onPressed: () => _cancelRequest(request),
                      child: const Text('Cancel'),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearch() {
    final useClientFilter = widget.onSearchReaders == null && !_useLiveData;
    final matches = useClientFilter
        ? _discoverableUsers
              .where((u) => _query.isEmpty || u.usernameLower.contains(_query))
              .toList()
        : _discoverableUsers;

    return _narrow(
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Search readers by username...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          _setQuery('');
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
              ),
              onChanged: _setQuery,
            ),
            if (_searching) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('No readers match your search.'))
                  : ListView(
                      children: [
                        for (final user in matches) _buildSearchResult(user),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResult(FriendProfile user) {
    final isFriend = _friends.any((f) => f.uid == user.uid);
    final sent = _outgoingRequests.any((r) => r.uid == user.uid);
    final incomingIdx = _incomingRequests.indexWhere((r) => r.uid == user.uid);
    final hasIncoming = incomingIdx != -1;

    final Widget trailing;
    if (isFriend) {
      trailing = FilledButton.tonalIcon(
        onPressed: null,
        icon: const Icon(Icons.check),
        label: const Text('Friends'),
      );
    } else if (sent) {
      trailing = FilledButton.tonalIcon(
        onPressed: null,
        icon: const Icon(Icons.schedule),
        label: const Text('Sent'),
      );
    } else if (hasIncoming) {
      trailing = FilledButton.icon(
        onPressed: () => _accept(_incomingRequests[incomingIdx]),
        icon: const Icon(Icons.check),
        label: const Text('Accept'),
      );
    } else {
      trailing = FilledButton.tonalIcon(
        onPressed: () => _sendRequest(user),
        icon: const Icon(Icons.person_add),
        label: const Text('Add Friend'),
      );
    }

    return Card(
      child: ListTile(
        leading: _avatar(user.displayName),
        title: Text(user.displayName),
        subtitle: Text('@${user.usernameLower}'),
        trailing: trailing,
      ),
    );
  }
}

class _FriendBooksSheet extends StatelessWidget {
  const _FriendBooksSheet({
    required this.friend,
    required this.future,
    required this.onClose,
    this.scrollController,
  });

  final FriendProfile friend;
  final Future<FriendBooksSnapshot> future;
  final VoidCallback onClose;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          child: Row(
            children: [
              CircleAvatar(
                child: Text(
                  friend.displayName.isEmpty
                      ? '?'
                      : friend.displayName[0].toUpperCase(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      friend.displayName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '@${friend.usernameLower}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: FutureBuilder<FriendBooksSnapshot>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Could not load books right now. Try again later.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }

              final data = snapshot.data ?? const FriendBooksSnapshot();
              if (data.isPrivate) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 40,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'This reader keeps their reading activity private.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }

              if (data.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No reading activity yet.'),
                  ),
                );
              }

              final headingStyle = theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              );

              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(16),
                children: [
                  if (data.currentlyReading.isNotEmpty) ...[
                    Text('Currently Reading', style: headingStyle),
                    const SizedBox(height: 8),
                    for (final book in data.currentlyReading)
                      _bookTile(book, 'Due: ${_formatDate(book.dueDate)}'),
                    const SizedBox(height: 16),
                  ],
                  if (data.pastBooks.isNotEmpty) ...[
                    Text('Previously Borrowed', style: headingStyle),
                    const SizedBox(height: 8),
                    for (final book in data.pastBooks)
                      _bookTile(
                        book,
                        book.returnedDate != null
                            ? 'Returned: ${_formatDate(book.returnedDate!)}'
                            : 'Rented: ${_formatDate(book.rentalDate)}',
                      ),
                    const SizedBox(height: 16),
                  ],
                  if (data.recentReviews.isNotEmpty) ...[
                    Text('Recent Reviews', style: headingStyle),
                    const SizedBox(height: 8),
                    for (final review in data.recentReviews)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(Icons.star, color: Colors.amber),
                          title: Text(
                            '${review.bookTitle} (${review.rating}/5)',
                          ),
                          subtitle:
                              review.text != null && review.text!.isNotEmpty
                              ? Text(
                                  review.text!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _bookTile(FriendBookEntry book, String subtitle) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: SizedBox(
          width: 40,
          height: 58,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: BookCover(url: book.bookCoverUrl, iconSize: 20),
          ),
        ),
        title: Text(book.bookTitle),
        subtitle: Text(subtitle),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)}';
  }
}
