# Google Stitch 设计提示词

## 项目概述
**项目名称：** 记账有方 (Count On It)
**类型：** Flutter 移动应用 (iOS/Android)
**目标用户：** 中国大陆消费者

## 核心功能
- 智能语音/文字记账
- 消费自动税务计算（增值税、消费税等）
- 电子发票OCR扫描识别
- 税务足迹追踪与分析
- 时间线式账本管理

## 目标用户画像
- 25-45岁城市白领
- 对个人财务管理和税务有需求
- 追求简洁高效的工具体验
- 习惯使用微信、支付宝等国内App

## 设计要求

### 视觉风格
- **风格：** 现代简洁、专业可信、清爽大气
- **参考：** 支付宝、微信支付、随手记
- **色调：** 
  - 主色：深蓝色 (#1E3A5F) - 专业可靠
  - 辅助色：绿色 (#4CAF50) - 增长收益
  - 强调色：橙色 (#FF9800) - 支出提醒
  - 背景：浅灰/白色为主

### 主要页面

#### 1. 首页/时间线账本
- 顶部：月度税务概览（综合税负率、月支出、已缴税额）
- 中间：时间线形式的消费记录列表
  - 每条记录显示：金额、商户、分类、税额
  - 支持上拉刷新、下拉加载
- 底部：智能输入栏（支持文字/语音/扫码/拍照）

#### 2. 记账输入栏
- 位置：页面底部固定
- 功能：文字输入、语音、扫描发票、拍照识别
- 快捷标签：餐饮、购物、交通等常用分类

#### 3. 账户管理
- 账户列表（现金、银行卡、支付宝、微信）
- 账户余额与流水

#### 4. 税务分析页
- 综合税负率环形图
- 各类别税负占比柱状图
- 历史趋势折线图

#### 5. 发票扫描页
- 相机取景框
- 二维码/条形码扫描
- OCR 文字识别结果预览

### 交互规范
- 单手操作优先（底部操作区）
- 重要操作有明确反馈（震动/动画）
- 加载状态有骨架屏或占位符
- 错误状态友好提示

### 响应式适配
- 手机竖屏为主
- 平板横屏支持
- 深色模式支持

---

## 给 Stitch 的完整提示词

```
Design a modern Flutter mobile app for Chinese consumers called "记账有方" (Count On It) - a smart bookkeeping and tax tracking application.

## App Purpose
Help users track expenses, calculate VAT and consumption taxes automatically, scan invoices, and visualize their tax footprint over time.

## Target Audience
- Urban professionals aged 25-45 in Mainland China
- Users familiar with apps like Alipay, WeChat Pay, and expense trackers

## Visual Style
- Clean, professional, and trustworthy
- Primary color: Deep Blue (#1E3A5F) for professionalism
- Accent: Green (#4CAF50) for income/growth, Orange (#FF9800) for expense alerts
- Material Design 3 with Chinese design sensibilities
- Light background with white/gray tones

## Key Screens to Design

### 1. Home/Timeline (Main View)
- Top: Monthly tax summary card (comprehensive tax rate, monthly expense, total tax paid)
- Middle: Timeline list of transactions with amount, merchant, category, and tax amount
- Bottom: Smart input bar with text, voice, scan invoice, and camera buttons

### 2. Smart Input Bar
- Floating at bottom for one-handed use
- Supports: text input, voice recording, QR/barcode scanning, camera capture
- Quick category tags: Dining, Shopping, Transport, etc.

### 3. Account Management
- List of accounts (Cash, Bank Card, Alipay, WeChat)
- Account balances and transaction history

### 4. Tax Analytics Dashboard
- Donut chart showing comprehensive tax rate
- Bar chart for tax breakdown by category
- Line chart for historical trends

### 5. Invoice Scanner
- Camera viewfinder with scan overlay
- QR code and barcode scanning
- OCR result preview before saving

## Design Requirements
- Single-handed operation friendly (controls at bottom)
- Clear feedback for important actions (haptic/animation)
- Skeleton screens or placeholders for loading states
- Friendly error messages
- Support for dark mode
- Mobile-first, portrait orientation

## Include These UI Components
- Transaction cards with amount, merchant, category chip, tax badge
- Bottom navigation bar (Home, Accounts, Analytics, Settings)
- Category selector chips
- Amount input with currency formatting (¥)
- Tax rate badges (6%, 13%, etc.)
- Processing/loading indicators
- Empty state illustrations
- Confirmation dialogs
```
