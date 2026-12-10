import 'package:get/get.dart';

/// English / Hindi strings. Use `'key'.tr`.
class Strings extends Translations {
  static const en = {
    'app': 'Voter CRM', 'signin': 'Sign in', 'signout': 'Sign out', 'login_hint': 'Email or mobile', 'password': 'Password',
    'server': 'Server address', 'welcome': 'Welcome back', 'welcome_sub': 'Sign in to manage your area',
    'home': 'Home', 'contacts': 'Contacts', 'complaints': 'Complaints', 'calendar': 'Calendar', 'more': 'More', 'tasks': 'My tasks',
    'alerts': 'Alerts', 'search': 'Search name, mobile or voter no.', 'search_place': 'Search village', 'filters': 'Filters',
    'total_contacts': 'Total contacts', 'villages': 'Villages', 'team': 'Team', 'pending': 'Pending', 'resolved': 'Resolved',
    'overdue': 'Overdue', 'today': 'Today', 'birthdays': 'Birthdays', 'anniversaries': 'Anniversaries', 'new_week': 'New this week',
    'by_area': 'Contacts by area', 'activity': 'Recent activity', 'upcoming': 'Upcoming', 'all': 'All', 'male': 'Male',
    'female': 'Female', 'other': 'Other', 'age': 'Age', 'status': 'Status', 'active': 'Active', 'shifted': 'Shifted',
    'deceased': 'Deceased', 'add_contact': 'Add contact', 'edit': 'Edit', 'delete': 'Delete', 'save': 'Save', 'cancel': 'Cancel',
    'name': 'Name', 'father': "Father's name", 'gender': 'Gender', 'dob': 'Date of birth', 'anniversary': 'Anniversary',
    'mobile': 'Mobile', 'address': 'Address', 'booth': 'Booth no.', 'voter_no': 'Voter list no.', 'village': 'Village',
    'notes': 'Notes', 'call': 'Call', 'whatsapp': 'WhatsApp', 'new_complaint': 'New complaint', 'title': 'Title',
    'description': 'Description', 'category': 'Category', 'department': 'Department', 'assign_to': 'Assign to', 'priority': 'Priority',
    'open': 'Open', 'in_progress': 'In progress', 'closed': 'Closed', 'follow_up': 'Follow-up', 'add_follow_up': 'Add follow-up',
    'resolve': 'Resolve', 'resolution': 'Resolution notes', 'escalate': 'Escalate', 'history': 'History', 'no_items': 'Nothing here yet',
    'areas': 'Areas', 'directory': 'Officials directory', 'performance': 'Team performance', 'reports': 'Reports',
    'notifications': 'Notifications', 'dark_mode': 'Dark mode', 'language': 'हिन्दी', 'saved_lists': 'Saved lists',
    'save_list': 'Save as list', 'export': 'Export CSV', 'import': 'Import Excel/CSV', 'apply': 'Apply', 'clear': 'Clear',
    'events': 'Meetings & events', 'new_event': 'New meeting', 'attended': 'Attended', 'invited': 'Invited',
    'works': 'Development work', 'completed': 'Completed', 'ongoing': 'Ongoing', 'proposed': 'Proposed',
    'my_work': 'My work', 'done': 'Done', 'delay_reason': 'Reason for delay', 'completion': 'Completion rate',
    'assigned': 'Assigned', 'follow_ups': 'Follow-ups', 'missed': 'Missed', 'log_call': 'Log call', 'outcome': 'Outcome',
    'duration': 'Duration (min)', 'retry': 'Retry', 'add_areas': 'Add areas', 'one_per_line': 'One name per line',
    'add_member': 'Add member', 'role': 'Role', 'area': 'Area', 'mark_all_read': 'Mark all read', 'profile': 'Village profile',
  };
  static const hi = {
    'app': 'वोटर CRM', 'signin': 'साइन इन', 'signout': 'साइन आउट', 'login_hint': 'ईमेल या मोबाइल', 'password': 'पासवर्ड',
    'server': 'सर्वर पता', 'welcome': 'फिर से स्वागत है', 'welcome_sub': 'अपने क्षेत्र को संभालने के लिए साइन इन करें',
    'home': 'होम', 'contacts': 'संपर्क', 'complaints': 'शिकायतें', 'calendar': 'कैलेंडर', 'more': 'और', 'tasks': 'मेरे कार्य',
    'alerts': 'सूचनाएँ', 'search': 'नाम, मोबाइल या वोटर सं. खोजें', 'search_place': 'गाँव खोजें', 'filters': 'फ़िल्टर',
    'total_contacts': 'कुल संपर्क', 'villages': 'गाँव', 'team': 'टीम', 'pending': 'लंबित', 'resolved': 'निस्तारित',
    'overdue': 'समय सीमा पार', 'today': 'आज', 'birthdays': 'जन्मदिन', 'anniversaries': 'सालगिरह', 'new_week': 'इस सप्ताह नए',
    'by_area': 'क्षेत्रवार संपर्क', 'activity': 'हाल की गतिविधि', 'upcoming': 'आगामी', 'all': 'सभी', 'male': 'पुरुष',
    'female': 'महिला', 'other': 'अन्य', 'age': 'आयु', 'status': 'स्थिति', 'active': 'सक्रिय', 'shifted': 'स्थानांतरित',
    'deceased': 'मृत', 'add_contact': 'संपर्क जोड़ें', 'edit': 'संपादित', 'delete': 'हटाएं', 'save': 'सहेजें', 'cancel': 'रद्द करें',
    'name': 'नाम', 'father': 'पिता का नाम', 'gender': 'लिंग', 'dob': 'जन्म तिथि', 'anniversary': 'सालगिरह',
    'mobile': 'मोबाइल', 'address': 'पता', 'booth': 'बूथ सं.', 'voter_no': 'वोटर लिस्ट सं.', 'village': 'गाँव',
    'notes': 'नोट्स', 'call': 'कॉल', 'whatsapp': 'व्हाट्सऐप', 'new_complaint': 'नई शिकायत', 'title': 'शीर्षक',
    'description': 'विवरण', 'category': 'श्रेणी', 'department': 'विभाग', 'assign_to': 'किसे सौंपें', 'priority': 'प्राथमिकता',
    'open': 'खुली', 'in_progress': 'प्रगति पर', 'closed': 'बंद', 'follow_up': 'फॉलो-अप', 'add_follow_up': 'फॉलो-अप जोड़ें',
    'resolve': 'निस्तारित करें', 'resolution': 'निस्तारण विवरण', 'escalate': 'आगे भेजें', 'history': 'इतिहास', 'no_items': 'अभी कुछ नहीं',
    'areas': 'क्षेत्र', 'directory': 'अधिकारी निर्देशिका', 'performance': 'टीम प्रदर्शन', 'reports': 'रिपोर्ट',
    'notifications': 'सूचनाएँ', 'dark_mode': 'डार्क मोड', 'language': 'English', 'saved_lists': 'सहेजी सूचियाँ',
    'save_list': 'सूची सहेजें', 'export': 'CSV निर्यात', 'import': 'Excel/CSV आयात', 'apply': 'लागू करें', 'clear': 'साफ़ करें',
    'events': 'बैठक व कार्यक्रम', 'new_event': 'नई बैठक', 'attended': 'उपस्थित', 'invited': 'आमंत्रित',
    'works': 'विकास कार्य', 'completed': 'पूर्ण', 'ongoing': 'चालू', 'proposed': 'प्रस्तावित',
    'my_work': 'मेरा काम', 'done': 'पूरा', 'delay_reason': 'देरी का कारण', 'completion': 'पूर्णता दर',
    'assigned': 'सौंपे गए', 'follow_ups': 'फॉलो-अप', 'missed': 'छूटे', 'log_call': 'कॉल दर्ज करें', 'outcome': 'परिणाम',
    'duration': 'अवधि (मिनट)', 'retry': 'फिर कोशिश करें', 'add_areas': 'क्षेत्र जोड़ें', 'one_per_line': 'प्रति पंक्ति एक नाम',
    'add_member': 'सदस्य जोड़ें', 'role': 'भूमिका', 'area': 'क्षेत्र', 'mark_all_read': 'सब पढ़ा हुआ', 'profile': 'गाँव प्रोफ़ाइल',
  };
  @override
  Map<String, Map<String, String>> get keys => {'en_IN': en, 'hi_IN': hi};
}
