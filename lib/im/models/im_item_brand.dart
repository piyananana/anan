// lib/im/models/im_item_brand.dart — ยี่ห้อสินค้า (user 2026-12-20 รายงานวิเคราะห์การขาย ระยะ 3: มิติยี่ห้อ)
// backend: /im/im_item_brand (controllers/im/imItemBrandController.js) · im_item.brand_id

class ImItemBrand {
  final int id;
  final String brandCode;
  final String brandNameTh;
  final String? brandNameEn;
  final String? description;
  final bool isActive;
  // จาก GET im_item_brand?with_usage=1 เท่านั้น (หน้าจอยี่ห้อสินค้า)
  final int itemCount;
  final int activeItemCount;

  const ImItemBrand({
    required this.id,
    required this.brandCode,
    required this.brandNameTh,
    this.brandNameEn,
    this.description,
    this.isActive = true,
    this.itemCount = 0,
    this.activeItemCount = 0,
  });

  String displayName(bool isEnglish) => isEnglish && (brandNameEn ?? '').isNotEmpty ? brandNameEn! : brandNameTh;

  factory ImItemBrand.fromJson(Map<String, dynamic> json) => ImItemBrand(
        id: (json['id'] as num).toInt(),
        brandCode: json['brand_code'] ?? '',
        brandNameTh: json['brand_name_th'] ?? '',
        brandNameEn: json['brand_name_en'],
        description: json['description'],
        isActive: json['is_active'] ?? true,
        itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
        activeItemCount: (json['active_item_count'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        if (id != 0) 'id': id,
        'brand_code': brandCode,
        'brand_name_th': brandNameTh,
        'brand_name_en': brandNameEn,
        'description': description,
        'is_active': isActive,
      };
}
