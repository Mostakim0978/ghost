// Copyright (c) 2026 Mostakim. All Rights Reserved.

import 'package:billmaster_pro/core/branding/app_brand.dart';
import 'package:material_ui/material_ui.dart';

/// English and Bengali (বাংলা) localization for Ghost.
class AppStrings {
  const AppStrings(this.locale);
  final Locale locale;

  bool get isBn => locale.languageCode == 'bn';

  static AppStrings of(BuildContext context) {
    final loc = Localizations.maybeLocaleOf(context) ?? const Locale('en');
    return AppStrings(loc);
  }

  String tr(String en, String bn) => isBn ? bn : en;

  // Navigation & Brand
  String get appName => AppBrand.appName;
  String get copyrightNotice => AppBrand.copyrightNotice;
  String get navDashboard => tr('Dashboard', 'ড্যাশবোর্ড');
  String get navCustomers => tr('Customers', 'গ্রাহক');
  String get navBills => tr('Bills', 'বিল');
  String get navPayments => tr('Payments', 'পেমেন্ট');
  String get navMore => tr('More', 'আরও');

  // Dashboard
  String get totalCustomers => tr('Total Customers', 'মোট গ্রাহক');
  String get activeCustomers => tr('Active Customers', 'সক্রিয় গ্রাহক');
  String get totalInvoices => tr('Total Invoices', 'মোট ইনভয়েস');
  String get paidInvoices => tr('Paid', 'পরিশোধিত');
  String get partialInvoices => tr('Partial', 'আংশিক');
  String get dueInvoices => tr('Due', 'বকেয়া');
  String get overdueInvoices => tr('Overdue', 'মেয়াদোত্তীর্ণ');
  String get todaysCollection => tr("Today's Collection", 'আজকের আদায়');
  String get monthlyCollection => tr('Monthly Collection', 'মাসিক আদায়');
  String get totalOutstanding => tr('Total Outstanding', 'মোট বকেয়া');
  String get monthlyExpenses => tr('Monthly Expenses', 'মাসিক খরচ');
  String get upcomingDue => tr('Upcoming Due', 'আসন্ন বকেয়া');
  String get recentPayments => tr('Recent Payments', 'সাম্প্রতিক পেমেন্ট');
  String get staffSummary => tr('Staff Collection Summary', 'স্টাফ আদায় সারসংক্ষেপ');
  String get performance => tr('Collection Performance', 'আদায় পারফরম্যান্স');

  // Actions
  String get addCustomer => tr('Add Customer', 'গ্রাহক যোগ করুন');
  String get generateBills => tr('Generate Monthly Bills', 'মাসিক বিল তৈরি');
  String get collectPayment => tr('Collect Payment', 'পেমেন্ট গ্রহণ');
  String get addExpense => tr('Add Expense', 'খরচ যোগ করুন');
  String get syncNow => tr('Sync Now', 'সিঙ্ক করুন');
  String get save => tr('Save', 'সংরক্ষণ');
  String get cancel => tr('Cancel', 'বাতিল');
  String get search => tr('Search', 'অনুসন্ধান');
  String get exportPdf => tr('Export PDF', 'পিডিএফ');
  String get exportExcel => tr('Export Excel', 'এক্সেল');

  // Modules
  String get services => tr('Services', 'সেবাসমূহ');
  String get dueManagement => tr('Due Management', 'বকেয়া ব্যবস্থাপনা');
  String get expenses => tr('Expenses', 'খরচ ব্যবস্থাপনা');
  String get reports => tr('Financial Reports', 'আর্থিক রিপোর্ট');
  String get staff => tr('Staff & Roles', 'স্টাফ ও রোল');
  String get organizations => tr('Organizations', 'প্রতিষ্ঠানসমূহ');
  String get syncCenter => tr('Cloud Sync Queue', 'ক্লাউড সিঙ্ক');
  String get backupRestore => tr('Backup & Restore', 'ব্যাকআপ ও রিস্টোর');
  String get notifications => tr('Notifications', 'নোটিফিকেশন');
  String get auditLogs => tr('Audit Logs & Devices', 'অডিট লগ ও ডিভাইস');
  String get settings => tr('Settings', 'সেটিংস');
}
