import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../auth.dart';
import '../services/friend_service.dart';
import '../services/librarian_service.dart';
import '../services/user_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/rating_badge.dart';
import '../widgets/responsive_shell.dart';
import 'book_admin_page.dart';
import 'book_overview_page.dart';
import 'friends_page.dart';
import 'history_page.dart';
import 'login_page.dart';
import 'profile_page.dart';
import 'recommendations_page.dart';
import 'remove_copies_page.dart';
import 'return_book_page.dart';

enum HomeSection {
  catalog,
  friends,
  history,
  recommendations,
  profile,
  bookAdmin,
  returnBook,
  removeCopies,
}

class _NavEntry {
  final HomeSection section;
  final NavDestinationItem item;
  const _NavEntry(this.section, this.item);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  User? get user => Auth().currentUser;
  bool _isLibrarian = false;
  HomeSection _section = HomeSection.catalog;
  StreamSubscription<User?>? _authSub;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _authSub = Auth().authStateChanges.listen((_) {
      if (!mounted) return;
      setState(() {
        if (user == null) {
          _isLibrarian = false;
          _section = HomeSection.catalog;
        }
      });
      _checkLibrarianStatus();
      _ensureProfileFields();
    });
  }

  Future<void> _ensureProfileFields() async {
    final currentUser = user;
    if (currentUser == null) return;
    await UserService.ensureProfileFields(
      uid: currentUser.uid,
      email: currentUser.email ?? '',
    );
  }

  Future<void> _checkLibrarianStatus() async {
    final currentUser = user;
    if (currentUser == null) return;
    final isLib = await LibrarianService.isLibrarianByUid(currentUser.uid);
    if (!mounted || user?.uid != currentUser.uid) return;
    setState(() => _isLibrarian = isLib);
  }

  Future<void> signOut() async {
    await Auth().signOut();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void navigateToLogin() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const LoginPage()),
    ).then((_) {
      if (!mounted) return;
      setState(() {});
      _checkLibrarianStatus();
      _ensureProfileFields();
    });
  }

  void _select(HomeSection section) => setState(() => _section = section);

  Future<void> _sendRequest(String targetUid) async {
    final uid = user?.uid;
    if (uid == null) throw StateError('Please sign in first.');
    await FriendService.sendFriendRequest(fromUid: uid, toUid: targetUid);
  }

  Future<void> _acceptRequest(String targetUid) async {
    final uid = user?.uid;
    if (uid == null) throw StateError('Please sign in first.');
    await FriendService.acceptFriendRequest(
      currentUid: uid,
      requesterUid: targetUid,
    );
  }

  Future<void> _declineRequest(String targetUid) async {
    final uid = user?.uid;
    if (uid == null) throw StateError('Please sign in first.');
    await FriendService.declineFriendRequest(
      currentUid: uid,
      requesterUid: targetUid,
    );
  }

  Future<void> _cancelRequest(String targetUid) async {
    final uid = user?.uid;
    if (uid == null) throw StateError('Please sign in first.');
    await FriendService.cancelFriendRequest(
      currentUid: uid,
      targetUid: targetUid,
    );
  }

  Future<void> _removeFriend(String targetUid) async {
    final uid = user?.uid;
    if (uid == null) throw StateError('Please sign in first.');
    await FriendService.removeFriend(currentUid: uid, friendUid: targetUid);
  }

  List<_NavEntry> _entries() {
    final loggedIn = user != null;

    _NavEntry entry(
      HomeSection section,
      String label,
      IconData icon,
      IconData selectedIcon, {
      bool enabled = true,
      bool librarian = false,
    }) {
      return _NavEntry(
        section,
        NavDestinationItem(
          label: label,
          icon: icon,
          selectedIcon: selectedIcon,
          onTap: () => _select(section),
          enabled: enabled,
          isLibrarianSection: librarian,
        ),
      );
    }

    return [
      entry(
        HomeSection.catalog,
        'Catalog',
        Icons.menu_book_outlined,
        Icons.menu_book,
      ),
      if (!_isLibrarian) ...[
        entry(
          HomeSection.friends,
          'Friends',
          Icons.people_outline,
          Icons.people,
          enabled: loggedIn,
        ),
        entry(
          HomeSection.history,
          'Rental History',
          Icons.history,
          Icons.history,
          enabled: loggedIn,
        ),
        entry(
          HomeSection.recommendations,
          'Recommendations',
          Icons.recommend_outlined,
          Icons.recommend,
          enabled: loggedIn,
        ),
      ],
      entry(
        HomeSection.profile,
        'Profile',
        Icons.person_outline,
        Icons.person,
        enabled: loggedIn,
      ),
      if (_isLibrarian) ...[
        entry(
          HomeSection.bookAdmin,
          'Add / Edit Book',
          Icons.library_add_outlined,
          Icons.library_add,
          librarian: true,
        ),
        entry(
          HomeSection.returnBook,
          'Return Book',
          Icons.assignment_return_outlined,
          Icons.assignment_return,
          librarian: true,
        ),
        entry(
          HomeSection.removeCopies,
          'Remove Copies',
          Icons.delete_sweep_outlined,
          Icons.delete_sweep,
          librarian: true,
        ),
      ],
    ];
  }

  /// The section to show, falling back to the catalog if it is not allowed.
  HomeSection get _visibleSection {
    if (user == null) return HomeSection.catalog;

    const readerOnly = {
      HomeSection.friends,
      HomeSection.history,
      HomeSection.recommendations,
    };
    const librarianOnly = {
      HomeSection.bookAdmin,
      HomeSection.returnBook,
      HomeSection.removeCopies,
    };

    if (_isLibrarian && readerOnly.contains(_section)) {
      return HomeSection.catalog;
    }
    if (!_isLibrarian && librarianOnly.contains(_section)) {
      return HomeSection.catalog;
    }
    return _section;
  }

  Widget _body(HomeSection section) {
    final uid = user?.uid ?? '';
    return switch (section) {
      HomeSection.catalog => _CatalogView(searchController: _searchCtrl),
      HomeSection.friends => FriendsPage(
        embedded: true,
        currentUserId: uid,
        onSendRequest: _sendRequest,
        onAcceptRequest: _acceptRequest,
        onDeclineRequest: _declineRequest,
        onCancelRequest: _cancelRequest,
        onRemoveFriend: _removeFriend,
      ),
      HomeSection.history => HistoryPage(userId: uid, embedded: true),
      HomeSection.recommendations => RecommendationsPage(
        userId: uid,
        embedded: true,
      ),
      HomeSection.profile => const ProfilePage(embedded: true),
      HomeSection.bookAdmin => const BookAdminPage(embedded: true),
      HomeSection.returnBook => const ReturnBookPage(embedded: true),
      HomeSection.removeCopies => const RemoveCopiesPage(embedded: true),
    };
  }

  @override
  Widget build(BuildContext context) {
    final section = _visibleSection;
    final entries = _entries();
    final idx = entries.indexWhere((e) => e.section == section);
    final selectedIndex = idx < 0 ? 0 : idx;

    return ResponsiveShell(
      title: entries[selectedIndex].item.label,
      selectedIndex: selectedIndex,
      destinations: [for (final e in entries) e.item],
      userEmail: user?.email,
      isLoggedIn: user != null,
      onAuthAction: user == null ? navigateToLogin : signOut,
      onBack: section == HomeSection.catalog
          ? null
          : () => _select(HomeSection.catalog),
      body: _body(section),
    );
  }
}

class _CatalogView extends StatefulWidget {
  const _CatalogView({required this.searchController});

  final TextEditingController searchController;

  @override
  State<_CatalogView> createState() => _CatalogViewState();
}

class _CatalogViewState extends State<_CatalogView> {
  final Stream<QuerySnapshot> _books = FirebaseFirestore
      .instance
      .collection('books')
      .snapshots();

  @override
  Widget build(BuildContext context) {
    final controller = widget.searchController;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: 'Search by title, author, or genre',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: controller.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(controller.clear),
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(child: _buildGrid()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGrid() {
    return StreamBuilder<QuerySnapshot>(
      stream: _books,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            children: [
              const Text(
                'Error loading data:',
                style: TextStyle(color: Colors.red),
              ),
              Text('${snapshot.error}', style: const TextStyle(fontSize: 12)),
            ],
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Text('No books in collection');
        }

        final q = widget.searchController.text.trim().toLowerCase();
        final filtered = snapshot.data!.docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          if ((data['retired'] as bool?) == true) return false;
          if (q.isEmpty) return true;
          final title = (data['title'] ?? '').toString().toLowerCase();
          final author = (data['author'] ?? '').toString().toLowerCase();
          final genre = (data['genre'] ?? '').toString().toLowerCase();
          return title.contains(q) || author.contains(q) || genre.contains(q);
        }).toList();

        if (filtered.isEmpty) {
          return const Text('No books match your search');
        }

        return GridView.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            childAspectRatio: 0.62,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
          ),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final doc = filtered[index];
            final data = doc.data() as Map<String, dynamic>;
            return _BookCard(book: {...data, 'id': doc.id});
          },
        );
      },
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book});

  final Map<String, dynamic> book;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => BookOverviewPage(bookData: book),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BookCover(url: book['coverUrl'] as String?),
                  if (ratingFor(book) case final rating?)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: RatingBadge(rating: rating),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(64) + 16,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (book['title'] ?? 'No title').toString(),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (book['author'] ?? 'Unknown author').toString(),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
