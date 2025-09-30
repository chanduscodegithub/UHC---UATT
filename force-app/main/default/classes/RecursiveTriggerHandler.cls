//Static variable which is set to true by default which is used to avoid recursion on triggers
//Used in : CM_DoNotSendCorrespondance_ValidationRule
public class RecursiveTriggerHandler {
	public static Boolean isFirstTime = true;
}