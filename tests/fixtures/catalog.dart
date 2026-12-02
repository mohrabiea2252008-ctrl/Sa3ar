// Test-only sample catalog. The app itself never shows sample data: it starts from the
// saved cache or a live fetch.
import 'package:flutter_application_1/engine/core.dart';

Map<PayMethod, double> _free() => {
  PayMethod.wallet: 0,
  PayMethod.instapay: 0,
  PayMethod.card: 0,
};

List<Product> buildCatalog() => [
  Product(
    id: 'pubg',
    name: 'PUBG 660 UC',
    category: 'Top-ups',
    aliases: ['pubg mobile uc', 'uc 660', 'ببجي'],
    history: [365, 362, 360, 355, 352, 350, 348, 345, 340],
    offers: [
      Offer(
        store: 'Carry1st Shop',
        base: 325,
        delivery: 'Instant top-up',
        fees: {
          PayMethod.wallet: 0,
          PayMethod.instapay: 0,
          PayMethod.fawry: 5,
          PayMethod.card: 15,
        },
      ),
      Offer(
        store: 'Third-party store',
        base: 325,
        verified: false,
        delivery: 'Manual SMS code',
        deliveryRank: 2,
        fees: {PayMethod.card: 15, PayMethod.fawry: 10},
      ),
      Offer(
        store: 'EGPStore',
        base: 322,
        shipping: 5,
        delivery: 'Instant code',
        fees: {PayMethod.card: 15, PayMethod.instapay: 0},
      ),
      Offer(
        store: 'Games World',
        base: 330,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.card: 15},
      ),
    ],
  ),
  Product(
    id: 'ff',
    name: 'Free Fire Diamonds',
    category: 'Top-ups',
    aliases: ['ff diamonds', 'free fire', 'فري فاير'],
    history: [210, 208, 205, 205, 200, 199, 199, 195],
    offers: [
      Offer(
        store: 'Carry1st Shop',
        base: 195,
        delivery: 'Instant top-up',
        fees: {..._free(), PayMethod.fawry: 5},
      ),
      Offer(
        store: 'Local key portal',
        base: 190,
        verified: false,
        delivery: 'Code by SMS',
        deliveryRank: 2,
        fees: {PayMethod.card: 12},
      ),
    ],
  ),
  Product(
    id: 'steam',
    name: 'Steam Wallet Card',
    category: 'Gift cards',
    aliases: ['steam gift card', 'steam card', 'ستيم'],
    history: [1120, 1110, 1100, 1090, 1075, 1060, 1050],
    offers: [
      Offer(
        store: 'EGPStore',
        base: 1050,
        delivery: 'Instant code',
        fees: {..._free(), PayMethod.wallet: 2},
      ),
      Offer(
        store: 'Carry1st Shop',
        base: 1090,
        delivery: 'Instant code',
        fees: {..._free(), PayMethod.fawry: 8},
      ),
      Offer(
        store: 'Marketplace keys',
        base: 1020,
        verified: false,
        delivery: 'Code by email',
        deliveryRank: 1,
        fees: {PayMethod.card: 25},
      ),
    ],
  ),
  Product(
    id: 'ps5',
    name: 'PlayStation 5 Slim',
    category: 'Gaming',
    aliases: ['ps5', 'playstation', 'sony console', 'بلايستيشن'],
    history: [29500, 29200, 29000, 28800, 28500, 28500],
    offers: [
      Offer(
        store: 'Amazon EG',
        base: 28500,
        delivery: 'Next-day delivery',
        deliveryRank: 1,
        fees: {PayMethod.card: 0},
        promos: {PayMethod.card: 500},
      ),
      Offer(
        store: 'Games World Egypt',
        base: 27900,
        shipping: 100,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.instapay: 0, PayMethod.card: 0},
      ),
    ],
  ),
  Product(
    id: 'rtx',
    name: 'RTX 4060 Graphics Card',
    category: 'GPU',
    aliases: ['gpu', 'graphics card', 'nvidia', 'كارت شاشة'],
    history: [16400, 16200, 16000, 15900, 15800, 15700],
    offers: [
      Offer(
        store: 'El Badr Group',
        base: 15800,
        shipping: 80,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.instapay: 0, PayMethod.card: 0},
      ),
      Offer(
        store: 'Sigma Computer',
        base: 15500,
        shipping: 100,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.instapay: 0, PayMethod.card: 0},
      ),
      Offer(
        store: 'Maximum Hardware',
        base: 16000,
        delivery: '1-2 business days',
        deliveryRank: 2,
        fees: {PayMethod.card: 0},
      ),
    ],
  ),
  Product(
    id: 'kb',
    name: 'Mechanical Keyboard',
    category: 'PC & Tech',
    aliases: ['keyboard', 'gaming keyboard', 'كيبورد'],
    history: [1650, 1600, 1600, 1550, 1500],
    offers: [
      Offer(
        store: 'Sigma Computer',
        base: 1500,
        shipping: 60,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.instapay: 0, PayMethod.card: 0},
      ),
      Offer(
        store: 'Noon EG',
        base: 1550,
        delivery: 'Express delivery',
        deliveryRank: 1,
        fees: {PayMethod.card: 0, PayMethod.fawry: 10},
      ),
    ],
  ),
  Product(
    id: 'laptop',
    name: 'Lenovo IdeaPad Laptop',
    category: 'Laptops',
    aliases: ['laptop', 'notebook', 'لابتوب'],
    history: [21500, 21200, 21000, 20800, 20500],
    offers: [
      Offer(
        store: 'Amazon EG',
        base: 20500,
        delivery: 'Next-day delivery',
        deliveryRank: 1,
        fees: {PayMethod.card: 0},
        promos: {PayMethod.card: 300},
      ),
      Offer(
        store: 'B.TECH',
        base: 20400,
        delivery: '1-3 business days',
        deliveryRank: 3,
        fees: {PayMethod.card: 0, PayMethod.instapay: 0},
      ),
      Offer(
        store: 'Noon EG',
        base: 20700,
        delivery: 'Express delivery',
        deliveryRank: 1,
        fees: {PayMethod.card: 0, PayMethod.fawry: 10},
      ),
    ],
  ),
];

