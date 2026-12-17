import 'estimate_service.dart';

import 'cart_screen.dart';

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import 'shop_settings.dart';

import 'package:flutter/material.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'catalog_support.dart';

import 'request_cooldown_service.dart';

import 'app_analytics_service.dart';

class ProductDetailsScreen extends StatefulWidget {
  final String? productId;

  const ProductDetailsScreen({super.key, this.productId});

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen>
    with TickerProviderStateMixin, CatalogState<ProductDetailsScreen> {
  int _selectedImageIndex = 0;

  final PageController _imagePageController = PageController();

  Timer? _imageSliderTimer;

  bool _addingToCart = false;

  Future<void> _addToCart() async {
    if (!_canUseBuyerActions || _addingToCart) return;

    final id = widget.productId;

    if (id == null) return;

    setState(() => _addingToCart = true);

    try {
      await EstimateService.addProduct(id);

      AppAnalyticsService.logAddToCart(
        productId: id,

        productName: (_product['productName'] ?? '').toString(),

        category: (_product['category'] ?? '').toString(),
      );

      if (!mounted) return;

      await Navigator.push(
        context,

        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(EstimateService.error(e))));
      }
    } finally {
      if (mounted) setState(() => _addingToCart = false);
    }
  }

  bool _sendingSample = false;

  Future<void> _requestSample() async {
    if (!_canUseBuyerActions || _sendingSample) return;

    // Confirm the sample request before performing any database operations.
    final shouldSubmit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Sample Request'),
        content: Text(
          'Are you sure you want to request a sample of '
          '"${(_product['productName'] ?? 'this product').toString()}"?',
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

    // Do not continue if the buyer selects No, closes the dialog,
    // or this screen is no longer mounted.
    if (shouldSubmit != true || !mounted) return;

    setState(() => _sendingSample = true);

    try {
      final user = FirebaseAuth.instance.currentUser;

      final productId = widget.productId;

      if (user == null || productId == null) {
        throw StateError('Please sign in as a Buyer.');
      }

      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final buyer = profile.data() ?? <String, dynamic>{};

      if (buyer['userType'] != 'Buyer' ||
          buyer['accountStatus'] != 'approved') {
        throw StateError('Only approved Buyers can request samples.');
      }

      final product = await FirebaseFirestore.instance
          .collection('products')
          .doc(productId)
          .get();

      final p = product.data();

      if (p == null || p['isActive'] != true || p['status'] != 'Approved') {
        throw StateError('This product is no longer available.');
      }

      await RequestCooldownService.submitSample({
        'buyerId': user.uid,

        'userName': '${buyer['firstName'] ?? ''} ${buyer['lastName'] ?? ''}'
            .trim(),

        'userMobile': (buyer['mobileNumber'] ?? '').toString(),

        'buyerEmail': user.email ?? '',

        'buyerAddress': (buyer['shopAddress'] ?? '').toString(),

        'shopName': (buyer['shopName'] ?? '').toString(),

        'productID': productId,

        'productName': (p['productName'] ?? '').toString(),

        'sellerId': (p['sellerId'] ?? '').toString(),

        'sellerShopName': (p['sellerShopName'] ?? '').toString(),

        'sampleImageUrl': (p['frontImage'] ?? '').toString(),

        'status': 'Pending',

        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      await showDialog<void>(
        context: context,

        builder: (c) => AlertDialog(
          title: const Text('Sample request submitted'),

          content: const Text(
            'Your sample request has been sent to our support team.',
          ),

          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),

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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is StateError
                  ? e.message.toString()
                  : 'Could not save sample request. Please check your connection and access permissions.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sendingSample = false);
      }
    }
  }

  StreamSubscription<User?>? _authSubscription;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roleSubscription;

  String? _roleUid;

  String? _userRole;

  bool _approvedBuyer = false;

  bool _roleLoading = true;

  bool _roleFailed = false;

  bool get _canUseBuyerActions =>
      _approvedBuyer &&
      _roleUid != null &&
      FirebaseAuth.instance.currentUser?.uid == _roleUid;

  void _watchUserRole() {
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      (user) {
        _roleSubscription?.cancel();

        if (!mounted) return;

        setState(() {
          _roleUid = user?.uid;

          _userRole = null;

          _approvedBuyer = false;

          _roleLoading = user != null;

          _roleFailed = false;
        });

        if (user == null) return;

        final uid = user.uid;

        _roleSubscription = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .snapshots()
            .listen(
              (doc) {
                if (!mounted || _roleUid != uid) return;

                final data = doc.data();

                setState(() {
                  _userRole = data?['userType']?.toString();

                  _approvedBuyer =
                      _userRole == 'Buyer' &&
                      data?['accountStatus'] == 'approved';

                  _roleLoading = false;

                  _roleFailed = !doc.exists;
                });
              },

              onError: (Object error) {
                if (!mounted || _roleUid != uid) return;

                setState(() {
                  _approvedBuyer = false;

                  _roleLoading = false;

                  _roleFailed = true;
                });
              },
            );
      },

      onError: (Object error) {
        if (!mounted) return;

        setState(() {
          _approvedBuyer = false;

          _roleLoading = false;

          _roleFailed = true;
        });
      },
    );
  }

  String get _buyerActionMessage {
    if (_roleLoading) return 'Checking account permissions…';

    if (_roleFailed) return 'Unable to verify account permissions.';

    if (_userRole == 'Buyer') return 'An approved Buyer account is required.';

    return 'This function is only for buyers.';
  }

  // Animation controllers

  AnimationController? _blinkingController;

  // Scroll controller for the automatically moving, manually scrollable
  // More Products list.
  final ScrollController _moreProductsScrollController = ScrollController();

  Timer? _moreProductsAutoScrollTimer;

  bool _isMoreProductsManuallyScrolling = false;

  bool _moreProductsPositionPending = false;

  bool _moreProductsLoopJumpPending = false;

  int _moreProductsConfiguredItemCount = -1;

  Map<String, dynamic> _product = {};

  String? _trackedProductId;

  void _trackProductView() {
    if (!_canUseBuyerActions) return;

    final productId = widget.productId?.trim() ?? '';

    if (productId.isEmpty || _trackedProductId == productId) return;

    _trackedProductId = productId;

    AppAnalyticsService.logProductView(
      productId: productId,

      productName: (_product['productName'] ?? '').toString(),

      category: (_product['category'] ?? '').toString(),
    );
  }

  late final Stream<QuerySnapshot<Map<String, dynamic>>>? _reviewsStream;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _reviews = [];

  bool _reviewsLoading = true;

  bool _reviewsFailed = false;

  bool _reviewDialogOpen = false;

  double get _averageRating => _reviews.isEmpty
      ? 0
      : _reviews.fold<double>(
              0,

              (sum, doc) => sum + (doc.data()['rating'] as num).toDouble(),
            ) /
            _reviews.length;

  late final Stream<DocumentSnapshot<Map<String, dynamic>>>? _detailsStream;

  String get _packages => (_product['howManyProductsInUnit'] ?? '').toString();

  // Show the package count together with its unit, e.g. 20 pcs or 2 kg.
  // Avoid repeating the unit if the saved package value already contains it.
  String get _packagesWithUnit {
    final packages = _packages.trim();
    final unit = _unitType.trim();

    if (packages.isEmpty) return '';
    if (unit.isEmpty || packages.toLowerCase().endsWith(unit.toLowerCase())) {
      return packages;
    }
    return '$packages $unit';
  }

  String get _material => _product['description'] ?? '';

  String get _warranty => (_product['warranty'] ?? '').isEmpty
      ? 'Not specified'
      : _product['warranty'];

  String get _unitType => (_product['unitTypes'] ?? '').toString();

  String get _currentRating {
    final rating = (_product['currentRating'] ?? '').toString().trim();

    return rating.isEmpty ? 'Not rated yet' : rating;
  }

  String get _productMrp => (_product['mrp'] ?? '').toString();

  String get _sellingPrice => (_product['sellingPrice'] ?? '').toString();

  String get _moq => _product['minOrderQuantity'] ?? '';

  List<String> get _images => ['frontImage', 'backImage']
      .map((k) => (_product[k] ?? '').toString().trim())
      .where((url) => url.isNotEmpty)
      .toList();

  void _startProductImageAutoSlider() {
    _imageSliderTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted ||
          !(ModalRoute.of(context)?.isCurrent ?? false) ||
          !_imagePageController.hasClients ||
          _images.length < 2) {
        return;
      }

      final nextIndex = (_selectedImageIndex + 1) % _images.length;
      _imagePageController.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _showExpandedImage() async {
    final images = _images;
    if (images.isEmpty) return;

    final initialIndex = _selectedImageIndex
        .clamp(0, images.length - 1)
        .toInt();
    final expandedPageController = PageController(initialPage: initialIndex);
    var currentIndex = initialIndex;
    Timer? expandedSliderTimer;

    if (images.length > 1) {
      expandedSliderTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
        if (!expandedPageController.hasClients) return;
        final nextIndex = (currentIndex + 1) % images.length;
        expandedPageController.animateToPage(
          nextIndex,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
        );
      });
    }

    try {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setExpandedState) => Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: SafeArea(
              child: Stack(
                children: [
                  PageView.builder(
                    controller: expandedPageController,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: images.length,
                    onPageChanged: (index) {
                      setExpandedState(() => currentIndex = index);
                    },
                    itemBuilder: (context, index) => Center(
                      child: Image.network(
                        images[index],
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white70,
                              size: 56,
                            ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ),
                  if (images.length > 1)
                    Positioned(
                      bottom: 24,
                      left: 0,
                      right: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Photo ${currentIndex + 1} of ${images.length}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              images.length,
                              (index) => AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: currentIndex == index ? 16 : 6,
                                height: 6,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: currentIndex == index
                                      ? Colors.white
                                      : Colors.white54,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      expandedSliderTimer?.cancel();
      expandedPageController.dispose();
    }
  }

  List<Map<String, dynamic>> get _moreProducts => catalogProducts
      .where(
        (p) =>
            (_product['sellerId'] ?? '').toString().isNotEmpty &&
            p['sellerId'] == _product['sellerId'] &&
            p['id'] != widget.productId &&
            p['isActive'] == true &&
            p['status'] == 'Approved',
      )
      .take(20)
      .map(
        (p) => {
          ...p,

          'title': p['productName'],

          'price': p['sellingPrice'],

          'icon': Icons.inventory_2_outlined,
        },
      )
      .toList();

  @override
  void initState() {
    super.initState();

    _watchUserRole();

    AppAnalyticsService.logScreenView('product_details');

    _detailsStream = widget.productId == null || widget.productId!.isEmpty
        ? null
        : FirebaseFirestore.instance
              .collection('products')
              .doc(widget.productId)
              .snapshots();

    _reviewsStream = _detailsStream == null
        ? null
        : FirebaseFirestore.instance
              .collection('products')
              .doc(widget.productId)
              .collection('reviews')
              .snapshots();

    // Minimum order badge blinking animation

    _blinkingController = AnimationController(
      vsync: this,

      duration: Duration(milliseconds: 800),
    )..repeat(reverse: true);

    // More Products continues moving automatically, while still allowing
    // the user to scroll it manually in either direction.
    _startMoreProductsAutoScroll();

    _startProductImageAutoSlider();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();

    _roleSubscription?.cancel();

    _blinkingController?.dispose();

    _moreProductsAutoScrollTimer?.cancel();

    _moreProductsScrollController.dispose();

    _imageSliderTimer?.cancel();

    _imagePageController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_detailsStream == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Product Details')),

        body: Center(child: Text('Select a product from the catalog.')),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _detailsStream,

      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text('Product Details')),

            body: Center(child: Text(catalogError(snapshot.error!))),
          );
        }

        if (!snapshot.hasData) {
          return Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        if (!snapshot.data!.exists) {
          return Scaffold(
            appBar: AppBar(title: Text('Product Details')),

            body: Center(child: Text('This product is no longer available.')),
          );
        }

        _product = catalogProduct(snapshot.data!);

        _trackProductView();

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _reviewsStream,

          builder: (context, reviewsSnapshot) {
            _reviewsLoading =
                !reviewsSnapshot.hasData && !reviewsSnapshot.hasError;

            _reviewsFailed = reviewsSnapshot.hasError;

            _reviews = reviewsSnapshot.data?.docs.toList() ?? [];

            _reviews.sort((a, b) {
              final x = a.data()['updatedAt'];

              final y = b.data()['updatedAt'];

              return (y is Timestamp ? y.millisecondsSinceEpoch : 0).compareTo(
                x is Timestamp ? x.millisecondsSinceEpoch : 0,
              );
            });

            return _buildDetails(context);
          },
        );
      },
    );
  }

  Future<void> _writeReview(Map<String, dynamic>? existing) async {
    if (!_canUseBuyerActions || _reviewDialogOpen) return;

    final uid = FirebaseAuth.instance.currentUser!.uid;

    final productId = widget.productId;

    if (productId == null) return;

    int rating = (existing?['rating'] as num?)?.toInt() ?? 0;

    String reviewText = (existing?['text'] ?? '').toString();

    bool saving = false;

    String? message;

    setState(() => _reviewDialogOpen = true);

    try {
      await showDialog<void>(
        context: context,

        barrierDismissible: false,

        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => PopScope(
            canPop: !saving,

            child: AlertDialog(
              title: Text(
                existing == null ? 'Write a review' : 'Edit your review',
              ),

              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    Wrap(
                      children: List.generate(
                        5,

                        (index) => IconButton(
                          tooltip: '${index + 1} stars',

                          onPressed: saving
                              ? null
                              : () => updateDialog(() => rating = index + 1),

                          icon: Icon(
                            index < rating ? Icons.star : Icons.star_border,

                            color: Colors.amber,
                          ),
                        ),
                      ),
                    ),

                    TextFormField(
                      initialValue: reviewText,

                      enabled: !saving,

                      maxLength: 1000,

                      minLines: 3,

                      maxLines: 5,

                      decoration: const InputDecoration(
                        labelText: 'Your review',

                        border: OutlineInputBorder(),
                      ),

                      onChanged: (value) => reviewText = value,
                    ),

                    if (message != null)
                      Text(message!, style: const TextStyle(color: Colors.red)),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),

                  child: const Text('Cancel'),
                ),

                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (rating < 1 || reviewText.trim().isEmpty) {
                            updateDialog(
                              () =>
                                  message = 'Choose stars and write a review.',
                            );

                            return;
                          }

                          if (!_canUseBuyerActions ||
                              FirebaseAuth.instance.currentUser?.uid != uid) {
                            updateDialog(
                              () => message =
                                  'Please sign in as an approved Buyer.',
                            );

                            return;
                          }

                          updateDialog(() {
                            saving = true;

                            message = null;
                          });

                          try {
                            await FirebaseFirestore.instance
                                .collection('products')
                                .doc(productId)
                                .collection('reviews')
                                .doc(uid)
                                .set({
                                  'rating': rating,

                                  'text': reviewText.trim(),

                                  'updatedAt': FieldValue.serverTimestamp(),
                                });

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          } catch (_) {
                            if (dialogContext.mounted) {
                              updateDialog(() {
                                saving = false;

                                message =
                                    'Could not save review. Check connection and permissions.';
                              });
                            }
                          }
                        },

                  child: Text(saving ? 'Saving…' : 'Save review'),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _reviewDialogOpen = false);
    }
  }

  Widget _buildDetails(BuildContext context) {
    final images = _images;
    final displayImages = images.isEmpty ? const [''] : images;
    final selectedIndex = _selectedImageIndex
        .clamp(0, displayImages.length - 1)
        .toInt();

    final Widget minOrderBadge = ShopMinimumBadge(
      sellerId: _product['sellerId'],
    );

    return Scaffold(
      backgroundColor: Colors.white,

      body: SafeArea(
        child: Column(
          children: [
            // ============================================================

            // MAIN SCROLLABLE CONTENT

            // ============================================================
            Expanded(
              child: SingleChildScrollView(
                physics: BouncingScrollPhysics(),

                padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),

                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    // ======================================================

                    // LEFT COLUMN

                    // ======================================================
                    Expanded(
                      flex: 6,

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          // Product photos slide automatically every three seconds.
                          Container(
                            height: 200,
                            width: double.infinity,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF7F8FA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                GestureDetector(
                                  onTap: images.isEmpty
                                      ? null
                                      : _showExpandedImage,
                                  child: PageView.builder(
                                    controller: _imagePageController,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: displayImages.length,
                                    onPageChanged: (index) {
                                      if (mounted) {
                                        setState(
                                          () => _selectedImageIndex = index,
                                        );
                                      }
                                    },
                                    itemBuilder: (context, index) =>
                                        catalogImage(
                                          displayImages[index],
                                          height: 200,
                                        ),
                                  ),
                                ),
                                if (images.length > 1)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 10,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: List.generate(
                                        images.length,
                                        (index) => AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          width: selectedIndex == index
                                              ? 16
                                              : 6,
                                          height: 6,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: selectedIndex == index
                                                ? const Color(0xFF0052FF)
                                                : Colors.white70,
                                            borderRadius: BorderRadius.circular(
                                              99,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Product Title
                          Text(
                            _product['productName'],

                            style: TextStyle(
                              fontSize: 18,

                              fontWeight: FontWeight.bold,

                              color: Colors.black,
                            ),
                          ),

                          SizedBox(height: 6),

                          const Text(
                            'Unit Price',

                            style: TextStyle(fontSize: 12),
                          ),

                          // Price
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,

                            textBaseline: TextBaseline.alphabetic,

                            children: [
                              Text(
                                (_product['unitPrice'] ?? '').toString(),

                                style: TextStyle(
                                  fontSize: 20,

                                  fontWeight: FontWeight.bold,

                                  color: Color(0xFF0052FF),
                                ),
                              ),

                              SizedBox(width: 8),

                              Text(
                                (_product['mrpUnitPrice'] ?? '').toString(),

                                style: TextStyle(
                                  fontSize: 12,

                                  color: Colors.grey.shade500,

                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: 16),

                          Text(
                            '${_product['stockStatus']} • ${_product['status']}',

                            style: TextStyle(
                              color: _product['inStock'] == true
                                  ? Colors.green
                                  : Colors.red,
                            ),
                          ),

                          SizedBox(height: 8),

                          // Product Highlights
                          Text(
                            'Product Highlights',

                            style: TextStyle(
                              fontSize: 14,

                              fontWeight: FontWeight.bold,

                              color: Colors.black,
                            ),
                          ),

                          SizedBox(height: 12),

                          _buildHighlightRow(
                            icon: Icons.currency_rupee_outlined,

                            label: 'Product Mrp',

                            value: _productMrp,
                          ),

                          _buildHighlightRow(
                            icon: Icons.currency_rupee_outlined,

                            label: 'Selling Price',

                            value: _sellingPrice,
                          ),

                          _buildHighlightRow(
                            icon: Icons.electric_meter_outlined,

                            label: 'Unit Type',

                            value: _unitType,
                          ),

                          _buildHighlightRow(
                            icon: Icons.widgets_outlined,

                            label: 'Packages',

                            value: _packagesWithUnit,
                          ),

                          _buildHighlightRow(
                            icon: Icons.production_quantity_limits,

                            label: 'Minimum Order Quantity',

                            value: _moq.toString(),

                            isLongText: true,
                          ),

                          _buildHighlightRow(
                            icon: Icons.verified_outlined,

                            label: 'Warranty',

                            value: _warranty,
                          ),

                          _buildHighlightRow(
                            icon: Icons.description_outlined,

                            label: 'Description',

                            value: _material,

                            isLongText: true,
                          ),

                          SizedBox(height: 16),
                        ],
                      ),
                    ),

                    SizedBox(width: 12),

                    // ======================================================

                    // RIGHT COLUMN

                    // ======================================================
                    Expanded(
                      flex: 4,

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          // ==================================================

                          // STORE DETAILS

                          // ==================================================
                          Container(
                            padding: EdgeInsets.all(12),

                            decoration: BoxDecoration(
                              color: Colors.white,

                              borderRadius: BorderRadius.circular(12),

                              border: Border.all(color: Colors.grey.shade200),
                            ),

                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: EdgeInsets.all(6),

                                      decoration: BoxDecoration(
                                        color: Color(0xFF0052FF),

                                        shape: BoxShape.circle,
                                      ),

                                      child: Icon(
                                        Icons.storefront,

                                        color: Colors.white,

                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),

                                SizedBox(height: 10),

                                Text(
                                  'Seller ID: ${_product['sellerId']}',

                                  style: TextStyle(
                                    fontSize: 12,

                                    color: Colors.grey.shade600,
                                  ),
                                ),

                                SizedBox(height: 4),

                                Text(
                                  _product['sellerShopName'],

                                  style: TextStyle(
                                    fontSize: 14,

                                    fontWeight: FontWeight.bold,
                                  ),
                                ),

                                SizedBox(height: 10),

                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [
                                    Icon(
                                      Icons.location_on_outlined,

                                      size: 14,

                                      color: Colors.grey.shade600,
                                    ),

                                    SizedBox(width: 2),

                                    Expanded(
                                      child: Text(
                                        _product['sellerShopAddress'],

                                        style: TextStyle(
                                          fontSize: 13,

                                          color: Colors.grey.shade600,

                                          height: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                SizedBox(height: 12),

                                // Blinking Minimum Order Badge
                                if (_blinkingController != null)
                                  FadeTransition(
                                    opacity: _blinkingController!,

                                    child: minOrderBadge,
                                  )
                                else
                                  minOrderBadge,
                              ],
                            ),
                          ),

                          SizedBox(height: 16),

                          // ==================================================

                          // MORE PRODUCTS HEADER

                          // ==================================================
                          Padding(
                            padding: EdgeInsets.only(
                              left: 16.0,
                            ), // Adjust the value as needed

                            child: Text(
                              'More Products',

                              style: TextStyle(
                                fontSize: 13,

                                color: Color(0xFF0052FF),

                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),

                          SizedBox(height: 10),

                          // ==================================================

                          // CONTINUOUS BOTTOM -> TOP PRODUCTS

                          // ==================================================
                          _buildMoreProductsAnimation(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ============================================================

            // FIXED BOTTOM ACTION BAR

            // ============================================================
            Container(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),

              decoration: BoxDecoration(
                color: Colors.white,

                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),

                    blurRadius: 10,

                    offset: Offset(0, -3),
                  ),
                ],
              ),

              child: Column(
                mainAxisSize: MainAxisSize.min,

                children: [
                  Row(
                    children: [
                      // Sample Button
                      Expanded(
                        flex: 4,

                        child: OutlinedButton(
                          onPressed: _canUseBuyerActions && !_sendingSample
                              ? _requestSample
                              : null,

                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: 10),

                            side: BorderSide(
                              color: _canUseBuyerActions
                                  ? Color(0xFF0052FF)
                                  : Colors.grey,
                            ),

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),

                          child: Column(
                            mainAxisSize: MainAxisSize.min,

                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,

                                children: [
                                  Icon(
                                    Icons.inventory_2_outlined,

                                    size: 14,

                                    color: _canUseBuyerActions
                                        ? Color(0xFF0052FF)
                                        : Colors.grey,
                                  ),

                                  SizedBox(width: 4),

                                  Text(
                                    'Sample',

                                    style: TextStyle(
                                      fontSize: 14,

                                      fontWeight: FontWeight.bold,

                                      color: _canUseBuyerActions
                                          ? Color(0xFF0052FF)
                                          : Colors.grey,
                                    ),
                                  ),
                                ],
                              ),

                              Text(
                                _sendingSample
                                    ? 'Submitting…'
                                    : 'Get product sample',

                                style: TextStyle(
                                  fontSize: 10,

                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      SizedBox(width: 12),

                      // Add To Cart Button
                      Expanded(
                        flex: 5,

                        child: ElevatedButton(
                          onPressed:
                              _canUseBuyerActions &&
                                  _product['inStock'] == true &&
                                  _product['isActive'] == true &&
                                  !_addingToCart
                              ? _addToCart
                              : null,

                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: 14),

                            backgroundColor: Color(0xFF0052FF),

                            elevation: 0,

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),

                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,

                            children: [
                              Icon(
                                Icons.shopping_cart_outlined,

                                size: 16,

                                color: Colors.white,
                              ),

                              SizedBox(width: 6),

                              Text(
                                _addingToCart ? 'Adding…' : 'Add to Cart',

                                style: TextStyle(
                                  fontSize: 14,

                                  fontWeight: FontWeight.bold,

                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  if (!_canUseBuyerActions) ...[
                    const SizedBox(height: 8),

                    Text(
                      _buyerActionMessage,

                      textAlign: TextAlign.center,

                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ======================================================================

  // MORE PRODUCTS ANIMATION

  // ======================================================================

  // Starts the automatic upward movement of the More Products list.
  // One complete product cycle takes approximately 18 seconds, matching
  // the speed of the previous animation.
  void _startMoreProductsAutoScroll() {
    _moreProductsAutoScrollTimer?.cancel();

    _moreProductsAutoScrollTimer = Timer.periodic(
      const Duration(milliseconds: 30),
      (timer) {
        if (!mounted ||
            !(ModalRoute.of(context)?.isCurrent ?? false) ||
            _isMoreProductsManuallyScrolling ||
            !_moreProductsScrollController.hasClients) {
          return;
        }
        final itemCount = _moreProducts.length;

        // Auto-scroll only when there are more than 7 products.
        if (itemCount <= 7) return;

        final position = _moreProductsScrollController.position;
        if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
          return;
        }

        final cycleHeight = itemCount * 52.0;
        final step = cycleHeight / 600.0; // 18 seconds at 30 ms per tick.
        final currentOffset = position.pixels;
        final maxOffset = position.maxScrollExtent;

        // Keep the list inside its repeated content. Moving by exactly one
        // cycle keeps the visible products in the same positions.
        if (currentOffset > maxOffset - cycleHeight) {
          _moreProductsScrollController.jumpTo(
            (currentOffset - cycleHeight).clamp(0.0, maxOffset).toDouble(),
          );
          return;
        }

        _moreProductsScrollController.jumpTo(
          (currentOffset + step).clamp(0.0, maxOffset).toDouble(),
        );
      },
    );
  }

  // Start in the middle of the repeated list so the user can immediately
  // scroll either upward or downward.
  void _scheduleMoreProductsInitialPosition(int itemCount) {
    if (_moreProductsConfiguredItemCount == itemCount ||
        _moreProductsPositionPending) {
      return;
    }

    _moreProductsPositionPending = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _moreProductsPositionPending = false;

      if (!mounted || !_moreProductsScrollController.hasClients) return;

      final position = _moreProductsScrollController.position;

      if (position.maxScrollExtent > 0) {
        _moreProductsScrollController.jumpTo(position.maxScrollExtent / 2);
      }

      _moreProductsConfiguredItemCount = itemCount;
    });
  }

  // Reposition by one identical product cycle near either end. This makes
  // the list feel continuous even when the user manually scrolls a long way.
  void _keepMoreProductsListLooping(ScrollMetrics metrics) {
    // Manual scrolling is allowed, but looping is disabled for 7 or fewer.
    if (_moreProducts.length <= 7) return;

    if (_moreProductsLoopJumpPending) return;

    final cycleHeight = _moreProducts.length * 52.0;
    if (cycleHeight <= 0) return;

    final pixels = metrics.pixels;
    final maxOffset = metrics.maxScrollExtent;

    if (pixels >= maxOffset - cycleHeight) {
      _scheduleMoreProductsLoopJump(-cycleHeight);
    } else if (pixels <= cycleHeight) {
      _scheduleMoreProductsLoopJump(cycleHeight);
    }
  }

  void _scheduleMoreProductsLoopJump(double adjustment) {
    if (_moreProductsLoopJumpPending) return;

    _moreProductsLoopJumpPending = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _moreProductsLoopJumpPending = false;

      if (!mounted || !_moreProductsScrollController.hasClients) return;

      final position = _moreProductsScrollController.position;
      final target = (position.pixels + adjustment)
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();

      _moreProductsScrollController.jumpTo(target);
    });
  }

  bool _onMoreProductsScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _isMoreProductsManuallyScrolling = true;
    }

    if (notification is ScrollEndNotification) {
      _isMoreProductsManuallyScrolling = false;
    }

    if (notification is ScrollUpdateNotification) {
      _keepMoreProductsListLooping(notification.metrics);
    }

    return false;
  }

  Widget _buildMoreProductsAnimation() {
    const double itemHeight = 52.0;
    const double viewportHeight = 380.0;

    final int itemCount = _moreProducts.length;

    if (catalogLoading || catalogFailure != null) {
      return SizedBox(height: viewportHeight, child: catalogNotice());
    }

    if (itemCount == 0) {
      return SizedBox(
        height: viewportHeight,
        child: Center(child: Text('No other products from this seller.')),
      );
    }

    if (itemCount > 7) {
      _scheduleMoreProductsInitialPosition(itemCount);
    }

    // Repeat the products so scrolling can continue in either direction.
    // ListView.builder creates only the visible rows, not the entire list.
    return SizedBox(
      height: viewportHeight,
      width: double.infinity,
      child: ClipRect(
        child: NotificationListener<ScrollNotification>(
          onNotification: _onMoreProductsScrollNotification,
          child: ListView.builder(
            controller: _moreProductsScrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.zero,
            itemExtent: itemHeight,
            itemCount: itemCount > 7 ? itemCount * 20 : itemCount,
            itemBuilder: (context, index) {
              final product = _moreProducts[index % itemCount];

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        ProductDetailsScreen(productId: product['id']),
                  ),
                ),
                child: _buildMoreProductItem(product),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMoreProductItem(Map<String, dynamic> item) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8),

      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,

        children: [
          Container(
            width: 36,

            height: 36,

            clipBehavior: Clip.antiAlias,

            decoration: BoxDecoration(
              color: Color(0xFFF7F8FA),

              borderRadius: BorderRadius.circular(8),
            ),

            child: catalogImage(
              (item['frontImage'] ?? '').toString(),

              width: 36,

              height: 36,
            ),
          ),

          SizedBox(width: 8),

          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,

              crossAxisAlignment: CrossAxisAlignment.start,

              mainAxisSize: MainAxisSize.min,

              children: [
                Text(
                  (item['title'] ?? '').toString(),

                  style: TextStyle(
                    fontSize: 11,

                    fontWeight: FontWeight.w600,

                    color: Colors.black87,

                    height: 1.1,
                  ),

                  maxLines: 2,

                  overflow: TextOverflow.ellipsis,
                ),

                SizedBox(height: 2),

                Text(
                  (item['price'] ?? '').toString(),

                  style: TextStyle(
                    fontSize: 11,

                    fontWeight: FontWeight.bold,

                    color: Color(0xFF0052FF),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ======================================================================

  // PRODUCT HIGHLIGHT ROW

  // ======================================================================

  Widget _buildHighlightRow({
    required IconData icon,

    required String label,

    required String value,

    bool isLongText = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.0),

      child: Column(
        children: [
          Row(
            crossAxisAlignment: isLongText
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,

            children: [
              Icon(icon, size: 16, color: Color(0xFF0052FF)),

              SizedBox(width: 8),

              SizedBox(
                width: 75,

                child: Text(
                  label,

                  style: TextStyle(
                    fontSize: 10.5,

                    fontWeight: FontWeight.w600,

                    color: Colors.grey.shade700,
                  ),
                ),
              ),

              Expanded(
                child: Text(
                  value,

                  style: TextStyle(
                    fontSize: 10.5,

                    fontWeight: FontWeight.w500,

                    color: Colors.black87,

                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),

          SizedBox(height: 8),

          Divider(height: 1, color: Colors.grey.shade200),
        ],
      ),
    );
  }
}
