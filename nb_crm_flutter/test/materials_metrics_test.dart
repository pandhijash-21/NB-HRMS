import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/erp/domain/resource_models.dart';

bool isLowStock(ErpMaterial m) {
  if (m.qtyAvailable <= 0) return true;
  if (m.qtyTotal > 0 && (m.qtyAvailable / m.qtyTotal <= 0.20)) return true;
  return m.qtyAvailable <= 5;
}

bool isOutOfStock(ErpMaterial m) => m.qtyAvailable <= 0;

void main() {
  group('Materials Stock & Alert Logic Tests', () {
    test('Calculates low stock when available is zero or negative', () {
      const outStock = ErpMaterial(
        id: 'mat-1',
        name: 'Cement',
        qtyTotal: 100,
        qtyUsed: 100,
        qtyAvailable: 0,
        qtyUsedToday: 5,
      );
      expect(isOutOfStock(outStock), isTrue);
      expect(isLowStock(outStock), isTrue);
    });

    test('Calculates low stock when stock is at or below 20% of total', () {
      const lowStock = ErpMaterial(
        id: 'mat-2',
        name: 'Steel Rods',
        qtyTotal: 100,
        qtyUsed: 85,
        qtyAvailable: 15, // 15% <= 20%
        qtyUsedToday: 2,
      );
      expect(isOutOfStock(lowStock), isFalse);
      expect(isLowStock(lowStock), isTrue);
    });

    test('Calculates low stock when available is <= 5 even if ratio is large', () {
      const lowSmallQty = ErpMaterial(
        id: 'mat-3',
        name: 'Safety Helmets',
        qtyTotal: 10,
        qtyUsed: 6,
        qtyAvailable: 4, // 4 <= 5
        qtyUsedToday: 0,
      );
      expect(isOutOfStock(lowSmallQty), isFalse);
      expect(isLowStock(lowSmallQty), isTrue);
    });

    test('Healthy stock item returns false for low stock', () {
      const healthy = ErpMaterial(
        id: 'mat-4',
        name: 'Bricks',
        qtyTotal: 1000,
        qtyUsed: 200,
        qtyAvailable: 800,
        qtyUsedToday: 50,
      );
      expect(isOutOfStock(healthy), isFalse);
      expect(isLowStock(healthy), isFalse);
    });

    test('Category search and filtering matches correctly', () {
      const materials = [
        ErpMaterial(id: '1', name: 'OPC 53 Cement', categoryCode: 'CEMENT', brand: 'UltraTech'),
        ErpMaterial(id: '2', name: '12mm TMT Bar', categoryCode: 'STEEL', brand: 'Tata Tiscon'),
        ErpMaterial(id: '3', name: 'CPVC Pipe 1 inch', categoryCode: 'PLUMBING', brand: 'Astral'),
      ];

      const query = 'cement';
      final matches = materials.where((m) {
        return m.name.toLowerCase().contains(query) ||
            (m.brand ?? '').toLowerCase().contains(query) ||
            (m.categoryCode ?? '').toLowerCase().contains(query);
      }).toList();

      expect(matches.length, equals(1));
      expect(matches.first.id, equals('1'));
    });
  });
}
