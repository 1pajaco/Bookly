import 'package:flutter/material.dart';
import '../widgets/responsive_shell.dart';

class FriendUserMock {
  final String uid;
  final String username;
  final String email;
  final String currentlyReading;

  const FriendUserMock({
    required this.uid,
    required this.username,
    required this.email,
    this.currentlyReading = 'Dune',
  });
}

enum FriendActivityType { borrowed, finished, reviewed }

class FriendActivityMock {
  final String friendUid;
  final String username;
  final FriendActivityType type;
  final String bookTitle;
  final DateTime createdAt;
  final int? rating;

  const FriendActivityMock({
    required this.friendUid,
    required this.username,
    required this.type,
    required this.bookTitle,
    required this.createdAt,
    this.rating,
  });
}

const List<FriendUserMock> _mockFriends = [
  FriendUserMock(
    uid: 'u1',
    username: 'ana.k',
    email: 'ana.k@example.com',
    currentlyReading: 'The Hobbit',
  ),
  FriendUserMock(
    uid: 'u2',
    username: 'luka_b',
    email: 'luka.b@example.com',
    currentlyReading: '1984',
  ),
];

const List<FriendUserMock> _mockRequests = [
  FriendUserMock(
    uid: 'u3',
    username: 'nina.m',
    email: 'nina.m@example.com',
    currentlyReading: 'Foundation',
  ),
];

const List<FriendUserMock> _mockDiscoverable = [
  FriendUserMock(
    uid: 'u4',
    username: 'jan.novak',
    email: 'jan.novak@example.com',
    currentlyReading: 'Dune',
  ),
  FriendUserMock(
    uid: 'u5',
    username: 'sara.p',
    email: 'sara.p@example.com',
    currentlyReading: 'Fahrenheit 451',
  ),
];

List<FriendActivityMock> _mockActivity() => [
  FriendActivityMock(
    friendUid: 'u1',
    username: 'ana.k',
    type: FriendActivityType.reviewed,
    bookTitle: 'Dune',
    rating: 5,
    createdAt: DateTime.now().subtract(const Duration(hours: 3)),
  ),
  FriendActivityMock(
    friendUid: 'u2',
    username: 'luka_b',
    type: FriendActivityType.borrowed,
    bookTitle: '1984',
    createdAt: DateTime.now().subtract(const Duration(days: 1)),
  ),
  FriendActivityMock(
    friendUid: 'u1',
    username: 'ana.k',
    type: FriendActivityType.finished,
    bookTitle: 'Foundation',
    createdAt: DateTime.now().subtract(const Duration(days: 4)),
  ),
];

/// Friends, incoming requests, reader search and friends' activity.
///
/// Backend wiring: pass the lists from Firestore streams and implement the
/// callbacks. Any list left null shows mock data. The UI updates immediately
/// and rolls back if a callback throws.
class FriendsPage extends StatefulWidget {
  final bool embedded;
  final List<FriendUserMock>? friends;
  final List<FriendUserMock>? incomingRequests;
  final List<FriendUserMock>? discoverableUsers;
  final List<FriendActivityMock>? activity;
  final ValueChanged<String>? onSearchChanged;
  final Future<void> Function(String targetUid)? onSendRequest;
  final Future<void> Function(String targetUid)? onAcceptRequest;
  final Future<void> Function(String targetUid)? onDeclineRequest;
  final Future<void> Function(String targetUid)? onRemoveFriend;

  const FriendsPage({
    super.key,
    this.embedded = false,
    this.friends,
    this.incomingRequests,
    this.discoverableUsers,
    this.activity,
    this.onSearchChanged,
    this.onSendRequest,
    this.onAcceptRequest,
    this.onDeclineRequest,
    this.onRemoveFriend,
  });

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  late List<FriendUserMock> _friends = List.of(widget.friends ?? _mockFriends);
  late List<FriendUserMock> _incomingRequests = List.of(
    widget.incomingRequests ?? _mockRequests,
  );
  late List<FriendUserMock> _discoverableUsers = List.of(
    widget.discoverableUsers ?? _mockDiscoverable,
  );
  late List<FriendActivityMock> _activity = List.of(
    widget.activity ?? _mockActivity(),
  );
  final Set<String> _sentRequestUids = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void didUpdateWidget(FriendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.friends, oldWidget.friends)) {
      _friends = List.of(widget.friends ?? _mockFriends);
    }
    if (!identical(widget.incomingRequests, oldWidget.incomingRequests)) {
      _incomingRequests = List.of(widget.incomingRequests ?? _mockRequests);
    }
    if (!identical(widget.discoverableUsers, oldWidget.discoverableUsers)) {
      _discoverableUsers = List.of(
        widget.discoverableUsers ?? _mockDiscoverable,
      );
    }
    if (!identical(widget.activity, oldWidget.activity)) {
      _activity = List.of(widget.activity ?? _mockActivity());
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function(String)? callback,
    String uid,
    VoidCallback undo,
  ) async {
    try {
      await callback?.call(uid);
    } catch (_) {
      if (!mounted) return;
      setState(undo);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That did not save. Try again.')),
      );
    }
  }

  void _removeFriend(FriendUserMock friend) {
    final index = _friends.indexOf(friend);
    setState(() => _friends.remove(friend));
    _run(
      widget.onRemoveFriend,
      friend.uid,
      () => _friends.insert(index.clamp(0, _friends.length), friend),
    );
  }

  void _accept(FriendUserMock request) {
    setState(() {
      _incomingRequests.remove(request);
      _friends.add(request);
    });
    _run(widget.onAcceptRequest, request.uid, () {
      _friends.remove(request);
      _incomingRequests.add(request);
    });
  }

  void _decline(FriendUserMock request) {
    setState(() => _incomingRequests.remove(request));
    _run(
      widget.onDeclineRequest,
      request.uid,
      () => _incomingRequests.add(request),
    );
  }

  void _sendRequest(FriendUserMock user) {
    setState(() => _sentRequestUids.add(user.uid));
    _run(
      widget.onSendRequest,
      user.uid,
      () => _sentRequestUids.remove(user.uid),
    );
  }

  void _setQuery(String value) {
    setState(() => _query = value.trim().toLowerCase());
    widget.onSearchChanged?.call(_query);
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
        TabBar(
          controller: _tabController,
          isScrollable: !isDesktop,
          tabAlignment: isDesktop ? TabAlignment.fill : TabAlignment.center,
          tabs: [
            Tab(text: 'Friends (${_friends.length})'),
            Tab(text: 'Requests (${_incomingRequests.length})'),
            const Tab(text: 'Find Readers'),
            const Tab(text: 'Activity'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildFriends(isDesktop),
              _buildRequests(),
              _buildSearch(),
              _buildActivity(),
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
        mainAxisExtent: 110,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _friends.length,
      itemBuilder: (context, index) {
        final friend = _friends[index];
        return Card(
          child: Center(
            child: ListTile(
              leading: _avatar(friend.username),
              title: Text(
                friend.username,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Reading: ${friend.currentlyReading}',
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
        );
      },
    );
  }

  Widget _buildRequests() {
    if (_incomingRequests.isEmpty) {
      return const Center(child: Text('No pending friend requests.'));
    }
    return _narrow(
      ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _incomingRequests.length,
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final request = _incomingRequests[index];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              // Buttons drop below the name on narrow screens.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _avatar(request.username),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(request.username),
                            if (request.email.isNotEmpty)
                              Text(
                                request.email,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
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
          );
        },
      ),
    );
  }

  Widget _buildSearch() {
    final matches = _discoverableUsers
        .where(
          (u) =>
              _query.isEmpty ||
              u.username.toLowerCase().contains(_query) ||
              u.email.toLowerCase().contains(_query),
        )
        .toList();

    return _narrow(
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Search readers by username or email...',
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

  Widget _buildSearchResult(FriendUserMock user) {
    final isFriend = _friends.any((f) => f.uid == user.uid);
    final sent = _sentRequestUids.contains(user.uid);

    return Card(
      child: ListTile(
        leading: _avatar(user.username),
        title: Text(user.username),
        subtitle: Text('Currently reading: ${user.currentlyReading}'),
        trailing: FilledButton.tonalIcon(
          onPressed: sent || isFriend ? null : () => _sendRequest(user),
          icon: Icon(sent || isFriend ? Icons.check : Icons.person_add),
          label: Text(
            isFriend
                ? 'Friends'
                : sent
                ? 'Sent'
                : 'Add Friend',
          ),
        ),
      ),
    );
  }

  Widget _buildActivity() {
    final friendIds = _friends.map((f) => f.uid).toSet();
    final items = _activity
        .where((a) => friendIds.contains(a.friendUid))
        .toList();

    if (items.isEmpty) {
      return const Center(child: Text('No activity from friends yet.'));
    }
    return _narrow(
      ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          final action = switch (item.type) {
            FriendActivityType.borrowed => 'borrowed',
            FriendActivityType.finished => 'finished',
            FriendActivityType.reviewed => 'rated',
          };
          final rating = item.rating == null ? '' : ' ${item.rating} out of 5';
          return Card(
            child: ListTile(
              leading: _avatar(item.username),
              title: Text('${item.username} $action ${item.bookTitle}$rating'),
              subtitle: Text(_timeAgo(item.createdAt)),
            ),
          );
        },
      ),
    );
  }

  String _timeAgo(DateTime time) {
    final diff = DateTime.now().difference(time);
    String plural(int n, String unit) => '$n $unit${n == 1 ? '' : 's'} ago';
    if (diff.inDays > 0) return plural(diff.inDays, 'day');
    if (diff.inHours > 0) return plural(diff.inHours, 'hour');
    if (diff.inMinutes > 0) return plural(diff.inMinutes, 'minute');
    return 'Just now';
  }
}
