import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:firebase_auth/firebase_auth.dart';

import 'package:flutter/material.dart';

import 'request_cooldown_service.dart';

import 'catalog_support.dart';

import 'product_details_screen.dart';

import 'estimated_order_screen.dart';

import 'upload_query_screen.dart';

import 'cart_screen.dart';

import 'profile_details_screen.dart';

import 'app_analytics_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with CatalogState<HomeScreen> {
  int _currentBottomIndex = 0;

  int _bannerIndex = 0;

  final PageController _bannerController = PageController();

  final ScrollController _categoryScrollController = ScrollController();

  Timer? _bannerTimer;

  Timer? _categoryTimer;

  Timer? _searchAnalyticsTimer;

  StreamSubscription<User?>? _authSubscription;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _profileSubscription;

  String? _profileUid;

  String _buyerName = '';

  String _buyerInitials = '';

  String _catalogSearch = '';

  String? _catalogCategory;

  String _text(dynamic value) => (value ?? '').toString();

  String _packagesWithUnit(dynamic packagesValue, dynamic unitValue) {
    final packages = _text(packagesValue).trim();
    final unit = _text(unitValue).trim();

    if (packages.isEmpty) return '';
    if (unit.isEmpty || packages.toLowerCase().endsWith(unit.toLowerCase())) {
      return packages;
    }
    return '$packages $unit';
  }

  List<Map<String, String>> get _categories => [
    {'name': 'All', 'icon': 'category', 'imageUrl': ''},

    ...catalogCategoryItems.map(
      (category) => {
        'name': category['name'] ?? '',

        'icon': 'category',

        'imageUrl': category['imageUrl'] ?? '',
      },
    ),
  ];

  List<Map<String, dynamic>> get _visibleProducts {
    return catalogProducts.where((product) {
      final searchableText =
          '${product['productName']} ${product['category']} '
          '${product['sellerShopName']} ${product['id']}';

      return product['isActive'] == true &&
          product['status'] == 'Approved' &&
          (_catalogCategory == null ||
              product['category'] == _catalogCategory) &&
          searchableText.toLowerCase().contains(_catalogSearch.toLowerCase());
    }).toList();
  }

  final List<String> _banners = const [
    'assets/01_electric.png',

    'assets/02_tracon_slider.png',
    'assets/03_agarbatti.png',
  ];

  @override
  void initState() {
    super.initState();

    _watchBuyerProfile();

    _startBannerAutoSlider();

    _startCategoryAutoSlider();

    AppAnalyticsService.logScreenView('buyer_home');
  }

  void _watchBuyerProfile() {
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      (user) {
        _profileSubscription?.cancel();

        _profileSubscription = null;

        if (!mounted) return;

        setState(() {
          _profileUid = user?.uid;

          _buyerName = '';

          _buyerInitials = '';
        });

        if (user == null) return;

        final uid = user.uid;

        _profileSubscription = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .snapshots()
            .listen(
              (snapshot) {
                if (!mounted || _profileUid != uid) return;

                final profile = snapshot.data();

                final firstName = _text(profile?['firstName']).trim();

                final lastName = _text(profile?['lastName']).trim();

                final parts = [
                  firstName,

                  lastName,
                ].where((part) => part.isNotEmpty).toList();

                final initials = parts
                    .map((part) => String.fromCharCode(part.runes.first))
                    .join()
                    .toUpperCase();

                setState(() {
                  _buyerName = parts.join(' ');

                  _buyerInitials = initials;
                });
              },

              onError: (Object error) {
                if (!mounted || _profileUid != uid) return;

                setState(() {
                  _buyerName = '';

                  _buyerInitials = '';
                });
              },
            );
      },

      onError: (Object error) {
        _profileSubscription?.cancel();

        _profileSubscription = null;

        if (!mounted) return;

        setState(() {
          _profileUid = null;

          _buyerName = '';

          _buyerInitials = '';
        });
      },
    );
  }

  void _startBannerAutoSlider() {
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!mounted ||
          !(ModalRoute.of(context)?.isCurrent ?? false) ||
          !_bannerController.hasClients ||
          _bannerController.position.isScrollingNotifier.value) {
        return;
      }

      final nextIndex = (_bannerIndex + 1) % _banners.length;

      _bannerController.animateToPage(
        nextIndex,

        duration: const Duration(milliseconds: 400),

        curve: Curves.easeInOut,
      );
    });
  }

  void _startCategoryAutoSlider() {
    _categoryTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted ||
          !(ModalRoute.of(context)?.isCurrent ?? false) ||
          !_categoryScrollController.hasClients ||
          _categoryScrollController.position.isScrollingNotifier.value) {
        return;
      }

      final maxScroll = _categoryScrollController.position.maxScrollExtent;

      if (maxScroll <= 0) return;

      final currentScroll = _categoryScrollController.offset;

      final targetScroll = currentScroll >= maxScroll - 1
          ? 0.0
          : (currentScroll + 80.0).clamp(0.0, maxScroll).toDouble();

      _categoryScrollController.animateTo(
        targetScroll,

        duration: const Duration(milliseconds: 500),

        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();

    _profileSubscription?.cancel();

    _bannerTimer?.cancel();

    _categoryTimer?.cancel();

    _searchAnalyticsTimer?.cancel();

    _bannerController.dispose();

    _categoryScrollController.dispose();

    super.dispose();
  }

  void _onCatalogSearchChanged(String value) {
    setState(() => _catalogSearch = value);

    _searchAnalyticsTimer?.cancel();
    if (value.trim().isEmpty) return;

    _searchAnalyticsTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      AppAnalyticsService.logProductSearch(
        searchTerm: value,
        resultCount: _visibleProducts.length,
      );
    });
  }

  void _onBottomNavTapped(int index) {
    if (index == 1) {
      Navigator.push(
        context,

        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
    } else if (index == 2) {
      Navigator.push(
        context,

        MaterialPageRoute(builder: (_) => const ProfileDetailsScreen()),
      );
    } else {
      // Retains the original bottom-tab behavior.

      setState(() => _currentBottomIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;

    final visibleProducts = _visibleProducts;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),

      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              // Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,

                  vertical: 12,
                ),

                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: const Color(0xFF0052FF),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/logo.png',
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return const Icon(
                              Icons.person_outline,
                              color: Colors.white,
                            );
                          },
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Text(
                            _buyerName.isEmpty ? 'Hi!' : 'Hi, $_buyerName!',

                            maxLines: 2,

                            overflow: TextOverflow.ellipsis,

                            style: const TextStyle(
                              fontSize: 14,

                              fontWeight: FontWeight.bold,

                              color: Colors.black,
                            ),
                          ),

                          const SizedBox(height: 2),
                        ],
                      ),
                    ),

                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,

                          MaterialPageRoute(
                            builder: (_) => const EstimatedOrdersScreen(),
                          ),
                        );
                      },

                      icon: const Icon(
                        Icons.assignment_outlined,

                        size: 16,

                        color: Color(0xFF0052FF),
                      ),

                      label: const Text(
                        'Estimate Order',

                        style: TextStyle(
                          fontSize: 12,

                          color: Color(0xFF0052FF),

                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,

                          vertical: 8,
                        ),

                        side: const BorderSide(color: Color(0xFF0052FF)),

                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Search and Upload Query
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,

                  vertical: 8,
                ),

                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,

                          borderRadius: BorderRadius.circular(12),

                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.03),

                              blurRadius: 10,

                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),

                        child: TextField(
                          onChanged: _onCatalogSearchChanged,

                          decoration: InputDecoration(
                            hintText: 'Search Your Products',

                            hintStyle: TextStyle(
                              color: Colors.grey.shade400,

                              fontSize: 14,
                            ),

                            prefixIcon: Icon(
                              Icons.search,

                              color: Colors.grey.shade400,
                            ),

                            border: InputBorder.none,

                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    Container(
                      height: 48,

                      width: 48,

                      decoration: BoxDecoration(
                        color: const Color(0xFF0052FF),

                        borderRadius: BorderRadius.circular(12),

                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0052FF).withOpacity(0.25),

                            blurRadius: 8,

                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),

                      child: IconButton(
                        icon: const Icon(
                          Icons.upload_file_outlined,

                          color: Colors.white,

                          size: 22,
                        ),

                        onPressed: () {
                          Navigator.push(
                            context,

                            MaterialPageRoute(
                              builder: (_) => const UploadQueryScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Categories
              SizedBox(
                height: 78,

                child: ListView.builder(
                  controller: _categoryScrollController,

                  scrollDirection: Axis.horizontal,

                  physics: const BouncingScrollPhysics(),

                  padding: const EdgeInsets.symmetric(horizontal: 10),

                  itemCount: categories.length,

                  itemBuilder: (context, index) {
                    final item = categories[index];

                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _catalogCategory = item['name'] == 'All'
                              ? null
                              : item['name'];
                        });
                      },

                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),

                        child: SizedBox(
                          width: 68,

                          child: Column(
                            children: [
                              Container(
                                width: 44,

                                height: 44,

                                clipBehavior: Clip.antiAlias,

                                decoration: const BoxDecoration(
                                  color: Color(0xFFEBF2FF),

                                  shape: BoxShape.circle,
                                ),

                                child: catalogCategoryImage(
                                  item['imageUrl'] ?? '',

                                  width: 44,

                                  height: 44,

                                  fallbackIcon: _getCategoryIcon(
                                    item['icon'] ?? 'category',
                                  ),
                                ),
                              ),

                              const SizedBox(height: 5),

                              Text(
                                item['name']!,

                                maxLines: 1,

                                overflow: TextOverflow.ellipsis,

                                textAlign: TextAlign.center,

                                style: const TextStyle(
                                  fontSize: 10.5,

                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Banner Carousel

              // Banner Carousel
              Column(
                children: [
                  SizedBox(
                    height: 170,

                    child: PageView.builder(
                      controller: _bannerController,

                      itemCount: _banners.length,

                      onPageChanged: (index) {
                        setState(() => _bannerIndex = index);
                      },

                      itemBuilder: (context, index) {
                        final banner = _banners[index];

                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,

                            vertical: 4,
                          ),

                          child: Container(
                            width: double.infinity,

                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),

                              color: const Color(0xFFF7F9FC),
                            ),

                            clipBehavior: Clip.antiAlias,

                            child: Image.asset(
                              banner,

                              width: double.infinity,

                              height: double.infinity,

                              fit: BoxFit.cover,

                              errorBuilder: (context, error, stackTrace) {
                                debugPrint('Banner error: $banner - $error');

                                return const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,

                                    size: 40,

                                    color: Colors.grey,
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 8),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,

                    children: List.generate(
                      _banners.length,

                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 250),

                        margin: const EdgeInsets.symmetric(horizontal: 3),

                        width: _bannerIndex == index ? 16 : 6,

                        height: 6,

                        decoration: BoxDecoration(
                          color: _bannerIndex == index
                              ? const Color(0xFF0052FF)
                              : Colors.grey.shade300,

                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Products
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),

                child: Column(
                  children: [
                    if (catalogLoading ||
                        catalogFailure != null ||
                        categoryFailure != null)
                      catalogNotice(),

                    if (!catalogLoading &&
                        catalogFailure == null &&
                        visibleProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),

                        child: Text('No products found.'),
                      ),

                    ...visibleProducts.map(
                      (product) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),

                        child: _buildProductCard(
                          productId: _text(product['id']),

                          imageUrl: _text(product['frontImage']),

                          title: _text(product['productName']),

                          sellerShopName: _text(product['sellerShopName']),

                          sellerShopAddress: _text(
                            product['sellerShopAddress'],
                          ),

                          price: _text(product['unitPrice']),

                          unit: _text(product['unitTypes']),

                          specs: {
                            'Packages:': _packagesWithUnit(
                              product['howManyProductsInUnit'],
                              product['unitTypes'],
                            ),

                            'Min quantity:': _text(product['minOrderQuantity']),

                            'Selling Price:': _text(product['sellingPrice']),

                            'Stock:': _text(product['stockStatus']),
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),

      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentBottomIndex,

        selectedItemColor: const Color(0xFF0052FF),

        unselectedItemColor: Colors.grey,

        onTap: _onBottomNavTapped,

        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.home_filled),

            label: 'Home',
          ),

          BottomNavigationBarItem(
            icon: Stack(
              clipBehavior: Clip.none,

              children: [
                const Icon(Icons.shopping_cart_outlined),

                Positioned(
                  right: -6,

                  top: -2,

                  child: Container(
                    padding: const EdgeInsets.all(3),

                    decoration: const BoxDecoration(
                      color: Color(0xFF0052FF),

                      shape: BoxShape.circle,
                    ),

                    child: const Text(
                      '•',

                      style: TextStyle(
                        color: Colors.white,

                        fontSize: 9,

                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            label: 'Cart',
          ),

          const BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),

            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard({
    required String productId,

    required String imageUrl,

    required String title,

    required String sellerShopName,

    required String sellerShopAddress,

    required String price,

    required String unit,

    required Map<String, String> specs,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),

            blurRadius: 8,

            offset: const Offset(0, 2),
          ),
        ],
      ),

      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Container(
                width: 100,

                height: 100,

                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9FC),

                  borderRadius: BorderRadius.circular(12),
                ),

                child: catalogImage(imageUrl, width: 100, height: 100),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [
                        Expanded(
                          child: Text(
                            title,

                            style: const TextStyle(
                              fontWeight: FontWeight.bold,

                              fontSize: 13,

                              color: Color(0xFF0052FF),
                            ),
                          ),
                        ),

                        const Icon(
                          Icons.favorite_border,

                          size: 18,

                          color: Colors.grey,
                        ),
                      ],
                    ),

                    const SizedBox(height: 6),

                    RichText(
                      text: TextSpan(
                        text: price,

                        style: const TextStyle(
                          fontSize: 15,

                          fontWeight: FontWeight.bold,

                          color: Colors.black,
                        ),

                        children: [
                          if (unit.trim().isNotEmpty)
                            TextSpan(
                              text: ' $unit',

                              style: const TextStyle(
                                fontSize: 11,

                                color: Colors.grey,

                                fontWeight: FontWeight.normal,
                              ),
                            ),
                        ],
                      ),
                    ),

                    if (sellerShopName.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        sellerShopName.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87,
                        ),
                      ),
                    ],

                    if (sellerShopAddress.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 13,
                            color: Colors.grey.shade600,
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              sellerShopAddress.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 6),

                    ...specs.entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),

                        child: Row(
                          children: [
                            SizedBox(
                              width: 90,

                              child: Text(
                                entry.key,

                                style: const TextStyle(
                                  fontSize: 11,

                                  color: Colors.grey,
                                ),
                              ),
                            ),

                            Expanded(
                              child: Text(
                                entry.value,

                                style: TextStyle(
                                  fontSize: 11,

                                  fontWeight: FontWeight.bold,

                                  color: entry.value == 'Out of Stock'
                                      ? Colors.red
                                      : Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,

                      MaterialPageRoute(
                        builder: (_) =>
                            ProductDetailsScreen(productId: productId),
                      ),
                    );
                  },

                  icon: const Icon(
                    Icons.visibility_outlined,

                    size: 16,

                    color: Color(0xFF0052FF),
                  ),

                  label: const Text(
                    'View Product',

                    style: TextStyle(fontSize: 12, color: Color(0xFF0052FF)),
                  ),

                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF0052FF)),

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _submitDirectEnquiry(
                    productId: productId,

                    productName: title,

                    imageUrl: imageUrl,
                  ),

                  icon: const Icon(
                    Icons.phone_outlined,

                    size: 16,

                    color: Colors.white,
                  ),

                  label: const Text(
                    'Send Enquiry',

                    style: TextStyle(fontSize: 12, color: Colors.white),
                  ),

                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0052FF),

                    elevation: 0,

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _submitDirectEnquiry({
    required String productId,

    required String productName,

    required String imageUrl,
  }) async {
    // Ask for confirmation before continuing with the enquiry submission.
    final shouldSubmit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Enquiry'),
        content: Text(
          'Are you sure you want to send an enquiry for "$productName"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );

    // Do not submit anything if the buyer selects No or closes the dialog.
    if (shouldSubmit != true || !mounted) return;

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please sign in as a Buyer.')),
          );
        }

        return;
      }

      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final data = profile.data() ?? <String, dynamic>{};

      if (data['userType'] != 'Buyer' || data['accountStatus'] != 'approved') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This function is only for approved Buyers.'),
            ),
          );
        }

        return;
      }

      await RequestCooldownService.submitEnquiry({
        'buyerId': user.uid,

        'buyerName': '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
            .trim(),

        'buyerEmail': user.email ?? '',

        'mobileNumber': _text(data['mobileNumber']),

        'buyerAddress': _text(data['shopAddress']),

        'shopName': _text(data['shopName']),

        'productId': productId,

        'productName': productName,

        'productImage': imageUrl,

        'status': 'submitted',

        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      await showDialog<void>(
        context: context,

        builder: (dialogContext) => AlertDialog(
          title: const Text('Enquiry submitted'),

          content: const Text(
            'Our support team will contact you within 24 hours.',
          ),

          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),

              child: const Text('OK'),
            ),
          ],
        ),
      );
    } on RequestCooldownException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not submit enquiry (${error.code}).')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit enquiry. Please try again.'),
          ),
        );
      }
    }
  }

  IconData _getCategoryIcon(String iconKey) {
    switch (iconKey) {
      case 'electrical':
        return Icons.power_outlined;

      case 'hardware':
        return Icons.build_outlined;

      case 'lighting':
        return Icons.lightbulb_outline;

      case 'plumbing':
        return Icons.water_drop_outlined;

      case 'sanitary':
        return Icons.sanitizer_outlined;

      case 'tools':
        return Icons.handyman_outlined;

      case 'paints':
        return Icons.format_paint_outlined;

      default:
        return Icons.category_outlined;
    }
  }
}
